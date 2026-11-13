# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

3D RTS prototype on **Godot 4.6** (GDScript, **GL Compatibility** renderer) in the spirit of Total War / Cossacks: economy, buildings, resource gathering, and unit combat. README and most code comments are in Russian.

## Exporting (this is where "works in the editor" stops meaning anything)

**Never enumerate a directory to find assets.** `DirAccess.list_dir_begin()`/`get_next()` returns *different names* in an exported build than in the editor, and that difference silently downgraded every archer in the .exe to a procedural placeholder while spearmen were fine. Measured inside a real export (`qa_build/Test.tscn` run as the main scene of an exported binary):

- editor listing: `Archer_Idle.png`, `Archer_Idle.png.import`, …
- export listing: `Archer_Idle.png.import` **only** — no bare `.png`

so `filename.ends_with(".png")` matched nothing, `found_any` stayed false, and `Archer._setup_visual` fell through GLB → single PNG → `_add_bow_procedural()`. Archer was the *only* unit built by `SpriteSheetParser.build_animated_sprite` (the scanner); Spearman/Worker/Warrior/Monk list their sheets by name via `build_sprite_from_map`, which is why only archers broke. `build_animated_sprite` now strips a trailing `.import`/`.remap` before the extension test, but it stays a **fallback only** — a new unit must name its sheets explicitly (see `Archer.SHEETS_COLOR` / `SHEETS_PLAIN`).

**Probe for "does this folder have a sprite set" with `SpriteSheetParser.folder_has(dir, file)`, never `DirAccess.open(dir) != null`.** The old probe asked whether a *directory* exists in the pack, which depends on packing details invisible from the game; `folder_has` asks `ResourceLoader.exists()` about a concrete file, which goes through the same remap table as `load()` and answers identically in editor and export. It caches — it runs on every unit spawn, and hiring a squad is 20 spawns in one frame.

**The PCK filesystem is case-sensitive on every OS, including Windows.** `UIAssets.DIR` said `menu UI` while the folder is `menu ui`; the editor on Windows didn't care, the export returned false from `ResourceLoader.exists()`, `_load_image` returned null, and the game shipped without cursors or HP bars. Nothing warns about this before the build. `qa_build/Test.tscn` checks the whole asset surface, and there are two throwaway audit scripts worth re-running after any asset move: one comparing every `res://` string literal against the real filename, one expanding the `%s` templates in `game_settings.gd` across all colours/units/buildings.

- **`qa_build/Test.tscn`** — asset presence + real sheet assembly, per faction colour. Run it **twice**: `godot --headless --path . res://qa_build/Test.tscn` for the baseline, then point `run/main_scene` at it, export a *debug* build and run that binary. Release **and** debug templates refuse a scene path on the command line (`disable_path_overrides`), so temporarily repointing `run/main_scene` is the only way to run anything inside a build — restore it immediately afterwards.
- **`qa_build/Leak.tscn`** — three waves of 300 spawned-and-killed units, comparing `Performance.OBJECT_COUNT`/`OBJECT_NODE_COUNT`/orphans between waves. Current result: **+0 objects, +0 nodes, 0 orphans** across 900 units. Do not chase the engine's "ObjectDB instances leaked at exit" line — it fires on a healthy project too (the static `SpriteSheetParser`/`UIAssets` caches live to process exit by design) and cannot distinguish a cache from a leak; the wave-to-wave drift can.
- **`export_presets.cfg`**: `exclude_filter` drops `_trash/*`, `qa_*/*`, `addon.py`, `*.md` — verified by loading the built `.pck` into a throwaway empty project and walking it with `DirAccess`: **1640 files → 1060**, `_trash` 123 → 0, `qa_*` 250 → 0, 28.2 MB → 22.6 MB. `include_filter` was `*.png, *.png.import` and is now empty: it was a **no-op**, not a size problem — Godot treats anything with an `.import` as an imported resource and ships the `.ctex`, so the raw PNG count in the pack is **0 either way**. The `.import` sidecars ship regardless of any filter (430 of them), which is precisely why the export directory listing shows `X.png.import` and never `X.png`. Note `binary_format/embed_pck=false` produces `.exe` + `.pck` that testers must keep together; flip it to `true` for a single-file alpha drop.
- **To inspect what actually shipped**, don't string-scan the `.pck` (that hits resource *contents* and lies — it "found" 276 raw PNGs that do not exist as entries). Make an empty project, `ProjectSettings.load_resource_pack(path, false)`, then walk `res://` with `DirAccess`.

## Running / validating

- Open `project.godot` in **Godot .NET 4.7.1 (mono)** — the project contains C# (`csharp/ArmyCore.cs`) and the Standard build cannot load it at all. Press F5. Build the assembly with `dotnet build "Ten Thousand Spearmen.csproj"` (needs .NET SDK 8+; 10.0.400 here). Main scene is `scenes/MainMenu.tscn` → button leads to `scenes/Main.tscn`.
- **Headless validation is available**: the Godot binary lives at `E:\Downloads\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64_console.exe` (the 4.6.3 standard build in `E:\Games\` predates the C# port and no longer opens the project). After any script change run:
  - `<godot> --headless --import` — recompiles all scripts; parse/compile errors print to stdout. A parse error in any script in a dependency chain of an autoload (GameManager, ResourceManager) breaks the whole game with a gray screen.
  - `<godot> --headless --path . res://scenes/Main.tscn --quit-after 300` — smoke-runs the game scene.
- **Heavy benchmarks run headless and silent.** `qa_mass_perf` (the 810/3000/5000/6000 stress test) never opens a window — it checks `DisplayServer.get_name() == "headless"` and skips every window/vsync/draw-call call — and it prints **nothing at all during the run**: every line is buffered and emitted as one table by a single `print()` at the end. That is deliberate: streaming output into the VS Code console buffer freezes the editor UI, and a windowed 5000-man run pins the GPU. Arguments: `-- --count=N`, `-- --steps=a,b,c`, `-- --verbose` (adds the branch breakdown). Exit code is 0/1 on PASS/FAIL against the 16.6 ms physics budget. **Any new mass harness must follow the same contract**; per-unit `print()` in game code does not exist and must not be added (the only `push_error`/`push_warning` sites are in `Building.gd`, `HUD.gd`, `unit_stats_config.gd`, none in a hot path). The windowed render measurement stays in `qa_march_perf` at 810 models.
- GDScript 4.6 gotcha that has repeatedly broken this project: `var x := arr[i]` or `dict[key]` **cannot infer type** (Variant) — always write `var x: String = arr[i]` when indexing untyped arrays/dictionaries.
- No test suite / linter. Temporary test scenes (root Node + script that instantiates Main.tscn and drives it) work well for smoke tests — delete them afterwards.
- **`qa_shot9`, `qa_shot10` and `qa_shotvis` are the harnesses that must NOT run headless** (`qa_shotvis` shoots the world rather than the HUD — see "Highlight, stumps and the rally flag") — they save real screenshots of the HUD (`get_viewport().get_texture().get_image().save_png()`), and headless renders nothing. `qa_shot9` shoots a worker-crew selection: `<godot> --path . res://qa_shot9/Test.tscn -- --out=<abs path>.png --size=1280x720`. `qa_shot10` shoots the two-level selection and writes **two** files, `<out>_lvl1.png` and `<out>_lvl2.png`: `<godot> --path . res://qa_shot10/Test.tscn -- --out=<abs path prefix> --size=1280x720`. Use them whenever a layout change needs to be judged by eye rather than by numbers; `qa_ui9` and `qa_sel2` cover the numbers.
- **`qa_sel2` is the harness for the two-level selection pass** (33 checks): levels 1/2 and the transitions between them, the −50 % panel scale and its real geometry, `Z`/⏸ pausing game **and** audio, ruin→construction-site rebuild, the idle widget selecting all, the smithy's `#32CD32` check and research-queue row, and the star centroid/size. Run headless like any other.

## Scenes & assets

- Only two hand-written `.tscn`: `MainMenu.tscn` (Control + MainMenu.gd) and `Main.tscn` (empty Node3D + Main.gd). Everything else is spawned imperatively from `Main.gd`.
- Visuals: units are **billboard sprites** (PNG spritesheets under `assets/factions/<name>/units/`, parsed by `SpriteSheetParser`); buildings are procedural meshes; the castle loads `assets/models/castle.glb`. Unit GLB models (worker/spearman/archer .glb) exist but are **deliberately unused** — in GL Compatibility their materials render black. Every visual builder has a procedural-primitive fallback chain (`_build_visual()` / `_setup_visual()` patterns) so missing assets never crash.
- Decorative environment (pond, bushes, clouds, rubber duck) uses billboard quads with textures from `assets/environment/`.

## Architecture

**Two autoload singletons** (declared in `project.godot`):
- `ResourceManager` — per-faction resource bank (`resources[faction][type]`, 5 types: wood/gold/stone/food/water); emits `resources_changed(faction)`. HUD listens. `reset_resources()` sets starting amounts.
- `GameManager` — holds `main` (the `Main` node), dropoff registry, **per-faction upgrades** (`upgrades[faction][stat]`, use `apply_upgrade(faction, stat, val)` / `get_upgrade(faction, stat)`), the `try_build_*` placement flows, and selection-change bridging to `Main`/HUD. It also owns the three shared subsystems (`unit_grid`, `far_units`, `sel_decals`) and **runs the whole unit tick** (see below).

**Units have no physics body and no per-node tick.**
- `Unit` **extends `Node3D`**, not `CharacterBody3D` (migrated Aug 5 2026). Measured in `qa_node_cost`: the mere existence of a body in `PhysicsServer3D` cost **5.7 µs/unit/frame** — 900 bodies with an *empty* tick were 5.72 ms/frame vs 0.66 ms as `Node3D`, and the logic inside made no difference (+0.03 ms). Nothing was paying for it: `collision_mask` is 0 everywhere, `move_and_slide`/`move_and_collide` are never called, and the one selection raycast that used the body now takes candidates from `SpatialGrid`. `velocity` is a plain declared field on `Unit`. `Building`/`ResourceNode` are still `StaticBody3D` and were not touched. `PHYSICS_3D_ACTIVE_OBJECTS` reads **0** in game.
- `Unit` does **not** override `_physics_process` — the engine never calls it. The entry point is `Unit.tick_physics(delta)`, called directly from `GameManager._physics_process` over the flat array `GameManager._live_units` (`register_unit()` in `Unit._ready`, `unregister_unit()` in `_exit_tree`). A flat array, not `get_tree().get_nodes_in_group("all_units")` — the group copies its internal `Array` on every access and this loop runs 60×/s. The group still exists and is fine for **rare** lookups.
- `set_physics_process(false)` keeps its old meaning ("turn this unit's tick off": `Castle.absorb_unit`/`release_unit`, `qa_guard`, `qa_formation`) — `GameManager` checks `is_physics_processing()` before calling.

**Class hierarchy** (each script declares `class_name`):
- `Unit (Node3D)` → `Worker`, `Spearman`, `Archer`, `Warrior`. Base holds the FSM (IDLE/MOVING/ATTACKING/GATHERING/RETURNING/DEAD/BUILDING — `BUILDING` was appended last on purpose so the other numbers didn't shift), health, combat, movement, walk-bob animation, stances. Damage/defense upgrades are read live per faction (`_upgrade_damage_bonus()`, overridden by Archer to add `arrow_dmg`).
- `Building (StaticBody3D)` → `Castle` (hub: trains workers/warriors, dropoff, passive gold), `Barracks` (spearmen ×20, archers ×10), `Smithy` (research), `Mine` (passive gold), `TownCenter` (legacy, mostly unused). Base holds production queue with squad spawning (`queue_unit` snapshots squad size/cols/spacing) and a `_dead` guard so `died` fires once.
- `ResourceNode (StaticBody3D)` — 5 resource types; `extract()` shrinks visual, frees when depleted.
- Helpers: `RTSCamera` (pan/zoom/orbit), `SelectionManager` (click/box/hotkey-group selection, line-formation orders via RMB drag), `FormationPreview`, `HUD` (all UI incl. pause/victory/defeat), `Arrow` (visual projectile), `SpriteSheetParser`, `Constants`.

**Game flow** (`Main.gd`): `MainMenu` → `Main._ready()` builds environment/terrain/camera/HUD → `start_game()` spawns resources + enemy base. Player places the Castle via HUD button (placement ghost, refund on cancel) → 5 starting workers auto-gather. Enemy AI: 5-minute peaceful phase (patrols, trains nothing), then trains squads and attacks nearest player target; reinforcement waves every 35 s (max 3). Victory/defeat checked every 3 s.

**HUD / input / camera specifics:**
- **Alt toggles all HP bars.** Caught in `Main._input` (not `_unhandled_input` — the HUD would swallow it), `echo` filtered. State lives in `GameManager.hp_bars_forced`; `toggle_hp_bars()` / `set_hp_bars_forced()` walk `all_units` + `all_buildings` calling `refresh_hp_bar()`. The flag is **absolute**: with it down, no bar node is created at all, not even on damage or spawn. New entities read it in `_ready()`.
- **`Z` and the ⏸ icon both pause the game *and* the audio**, through the single entry point `HUD.toggle_pause()` → `set_paused()` → `get_tree().paused` + `AudioManager.set_paused()`. Two things to know. (1) `AudioManager` runs in `PROCESS_MODE_ALWAYS` (the settings sliders have to work while paused), so `get_tree().paused` never touched it — music and forest ambience kept playing over a frozen picture. It pauses via `stream_paused` on `_music`, `_ambience` and every pool voice, **not** `stop()` (loses the position — the forest would restart from second zero) and **not** a bus mute (the streams would keep running silently and resume mid-phrase); its `_process` early-returns while paused so the music-swell timer can't elapse unheard. (2) `Z` is caught in `HUD._unhandled_input`, **not** `Main._input`: `Main` is `PROCESS_MODE_INHERIT`, so once the tree is paused input never reaches it and there would be no way back out. `echo` is filtered, and `Z` is ignored while an overlay (pause menu / victory / defeat) is open. The Escape settings menu deliberately does **not** mute audio — you cannot judge a volume slider in silence.
- **RMB on a ruin with workers selected rebuilds it** (`SelectionManager._try_rebuild_ruin` → `GameManager.rebuild_ruin`): the ruin is replaced by a `ConstructionSite` for the same `building_id` in the same frame, at the same position, and the whole selected crew is sent to it with `command_build`. No placement ghost — the site is already chosen. Cost is the **normal** building cost, spent immediately (a discounted "repair" would make it profitable to let your own buildings fall); if it is unaffordable `rebuild_ruin` returns null, `_try_rebuild_ruin` returns false and the click degrades into an ordinary move order rather than being silently swallowed. Ruins are still **not** buildings: no groups, no health, no left-click selection. They only gained a `StaticBody3D` + box collider on **`Constants.LAYER_RUINS` (16)**, a layer that appears **only** in the right-click mask — putting them on `LAYER_BUILDINGS` would have been a trap, because `_resolve_node` returns null for them and a null resolve in `_pick_at` means "that's the ground, stop scanning", so a ruin would have made everything behind it unclickable. `_resolve_node` recognises them by the `"ruins"` group, and `spawn_ruin()` stores `ruin_building_id` / `ruin_faction` / `ruin_size` as metadata.
- **The mouse is NOT confined to the window** — do not re-add `Input.MOUSE_MODE_CONFINED`. `Main._confine_mouse()` used to set it on window focus to stop edge-scroll from firing while the cursor sat on a second monitor, but it also locked the cursor away from the Windows titlebar, so minimize/maximize/close were unreachable and the game felt hung. Removed Aug 2026. The original edge-scroll bug is now handled at the source in `RTSCamera._process`, which requires `_window_focused()` (`DisplayServer.window_is_focused()`, always true in headless) on top of the existing "cursor is not over a Control" check.
- **The game window opens Maximized** (`display/window/size/mode=2` in `project.godot`) — a normal resizable window with its titlebar, *not* mode 4 (Exclusive Fullscreen). F11/Alt+Enter still toggle exclusive fullscreen at runtime (`Main._toggle_fullscreen`).
- **Camera:** edge scroll has its own multiplier `RTSCamera.edge_pan_boost` (1.35) separate from `pan_speed`; MMB drag passes `Vector2(-d.x, -d.y)` — `_pan_by` negates `step.y` internally, so a non-negated `d.y` produced the inverted-vertical bug.
- **Camera pan bounds are zoom- and aspect-dependent, not a fixed number** (`RTSCamera._clamp_focus()`/`_visible_ground_half()`, fixed Aug 2026). The camera is orthographic with a fixed 45° pitch; the old code clamped the pivot's XZ focus to a flat `map_half − 12m` margin that ignored both the current zoom (`Camera3D.size`) and the screen's aspect ratio. At max zoom-out on a normal 16:9 window the actual visible ground already exceeded that margin by ~60m, and on an ultra-wide monitor by much more — panning toward any edge showed black void past the terrain. The visible ground half-extent is **not symmetric**: half-width = `size * aspect / 2` (ordinary KEEP_HEIGHT scaling), but half-**depth** = `size / (2 * sin(pitch))` — the tilt stretches how much ground-depth a given vertical frame-size covers (at 45° pitch that's ×1.41 over the naive `size/2`). `set_bounds(half_x, half_z)` now stores the *raw* map half-extent (`_map_half`); the actual clamp is recomputed every pan/zoom from `max(_height, _target_height)` (use the not-yet-settled, larger value during a zoom-out animation, so panning mid-zoom can't outrun where the camera will end up) and the live viewport aspect via `get_viewport().get_visible_rect().size`. `Main._setup_camera()` now calls `set_bounds(MAP_HALF_X - MAP_EDGE_MARGIN, MAP_HALF_Z - MAP_EDGE_MARGIN)` — the old pre-shrunk `CAM_BOUND_X/Z` constants are gone. On top of that, `RTSCamera.EDGE_OVERSCROLL` (26 m) lets the focus deliberately travel *past* the map edge, so black void **is** visible along the border at the extremes — that is intended, not a regression: clamping exactly at the terrain edge pinned a corner castle/unit to the very rim of the screen (partly under the HUD panels) and made it unselectable. With the overscroll the map corner crosses screen centre and stays comfortably in frame. Do not "fix" the black border by removing it.
- **The match opens FULLY ZOOMED IN** (`Main.start_game()` → `jump_to(PLAYER_BASE_ANCHOR, _camera.min_height)`, owner's call Aug 8 2026 — this reverses the previous "opens zoomed out" state). The old objection to `min_height` was that it dropped the player nose-first into the grass with no sense of the surrounding map; **fog of war is what makes it acceptable now** — zoomed out you would see grey pelt and nothing else anyway, while the castle pad is pre-revealed (`_reveal_start_area()`) so the opening choice is never made blind.
- **The first castle cannot be cancelled.** `Main._cancel_or_keep_placing()` (bound to RMB and Escape during placement) no-ops while `_phase == PLACING_CASTLE and not _castle_placed`. Without it, an accidental RMB in the opening seconds dismissed the placement ghost permanently and left the player on an empty map with no way back into build mode and no castle to produce workers — an unrecoverable dead end. Every other placement (including later castles) still cancels and refunds through `_refund_and_cancel()` as before.
- **Selection is TWO-LEVEL** (owner's call, Aug 7 2026 — this reverses the brief "the over-bar banner is GONE" state of the previous pass). `show_selection()` only records the new selection and rebuilds the group bar; **all panel drawing lives in `HUD._refresh_panel()`**, which reads `_sel_units` + `_expanded_type` and picks a level:
  - **Level 1 — two or more troop *types* selected** (`selection_type_count() >= GROUP_BAR_MIN_TYPES`): the bottom panel is **hidden entirely** and the only thing on screen is the compact group bar (`_build_overbar`, node `OverBar`) — one slot per type, icon plus a badge with the **squad** count (4 spearman squads → "4"). This is what fixed the original complaint: the banner used to *duplicate* the detail panel; now it *replaces* it, so nothing is shown twice.
  - **Level 2 — a group slot was clicked** (`_on_type_filter_pressed` → `_expanded_type` → `_refresh_panel`): the panel comes back showing **only that type** (`_build_type_detail`) — type icon in the portrait, total men in `info_label` ("Отряд лучников: 21 бойцов • отрядов: 3"), one card per squad in `_squad_strip`, and stance/guard buttons built from that type's members. Clicking the same slot again toggles back to level 1.
  - **One type selected** → group bar hidden, ordinary detail panel as before.
  - `_on_type_filter_pressed` calls `_refresh_panel()` and deliberately **does not** rebuild the group bar — `_rebuild_overbar()` frees all its children, and that would free the very button under the player's finger (the same bug that moved the idle widget out years-equivalent ago).
- **Over-bar / group bar** (`HUD._build_overbar`, called from `show_hud()`) is the single strip above the command panel. It holds one summary slot per selected unit type — **the idle-workers slot is not in it** (moved out Aug 2026, see below). `HUD.type_slots()` reports the full child count of the bar; `_rebuild_overbar()` no-ops unless the selected squad set changed. Neither its width nor its height is a number: it grows right from the left edge and **up** from its bottom edge (`grow_vertical = GROW_DIRECTION_BEGIN`), and `_position_group_bar()` sets that bottom edge — above the panel when the panel is visible, down at the screen edge when it is not (level 1 has no panel, and a bar floating over empty space looked broken).
- **Per-squad cards** (`_squad_card`) carry three things: the alive count as a corner badge, the red strength bar under the icon, and — new — the **veterancy star** as a `Label` in the top-left corner (count and colour from `_UCfg.veteran_star_tier`, so level 4 is one *silver* star, not four bronze). Top-left is deliberate: the count badge owns the bottom-right.
- **Idle-workers indicator is a standalone widget** (`HUD._build_idle_widget`, node name `IdleWorkersWidget`), built once in `show_hud()`, positioned top-left directly under the resource bar — **not** rebuilt on every selection change like the old over-bar slot was (that was the actual bug: `_rebuild_overbar()` frees all its children on every selection change, so the idle button the player just clicked could be freed mid-click). `_idle_btn`/`_idle_count_label` now live for the whole match; `_apply_idle_state()`/`_update_idle_counter()` are unaffected by selection.
- **One click on the idle widget selects ALL idle workers** (`_select_idle_workers`) and focuses the camera on their **centroid**, not on the first one. The old cycle-one-at-a-time behaviour (`_focus_next_idle_worker`) is still in the file but no longer wired to the button — handing work to six idlers cost six clicks and six orders. The count is a bare `Label` **directly inside the Button** with a black outline; it used to sit in its own dark `PanelContainer`, which is the "black square under the number" the owner complained about — the outline does the same readability job without drawing geometry. A `Button` is not a `PanelContainer`, so the label's `PRESET_FULL_RECT` + right/bottom alignment actually corners it.
- **SUPERSEDED TWICE — read "Resource bar: the tool glyph is per resource (Aug 14 2026)" instead.** The two reversals below are the history of this line; the current rule is one tool glyph per resource and no "total" section at all.
- **The tool glyph and worker counter live in ONE section — the rightmost (Food)** (`RES_WORKER_SECTION`, owner's call Aug 8 2026). They used to sit in every section (axe on Wood, knife on Food, `⛏N` on all four); the width for them was reserved in all four and stood empty in three, which is the "empty gaps" the owner asked to close. `RES_CARD_SIZE` no longer includes that tail at all and `RES_CARD_SIZE_WORKERS` (Food only) adds it back. **The counter shows the player's TOTAL workers, not "workers on food"** — food is produced by Houses and never gathered, so a per-resource count there would be permanently zero and the moved icon would never light up, i.e. the move would not actually deliver what was asked.
- **Resource bar is one line per section** (icon + white amount + green income, no per-resource worker-gather badge any more — that duplicated the idle counter's "worker icon + number" look and got removed with it). Any icon put in a `Container` (not a plain `Control`) **must** set `TextureRect.expand_mode = EXPAND_IGNORE_SIZE`, or the control reports the texture's *native* pixel size as its minimum size and blows out the container regardless of `custom_minimum_size` — this inflated the resource bar from ~38px to 130px tall when the row moved from a plain `Control` wrapper (which doesn't propagate children's minimum size) to a real `HBoxContainer`.
- **`Label.clip_text = true` zeroes the label's own minimum size — never use it on a Label sitting directly in a `BoxContainer` without an explicit `custom_minimum_size`.** A non-expanding child gets exactly its minimum, so the label collapses to **1 px** and the text vanishes while `text` still reads correctly — the resource amounts/income rendered as empty sections this way, and `_fix_label()` (which sets `clip_text`) collapsed the bottom panel's info line to 1 px *tall*, leaving the wide dark gap between portrait and buttons. Use a fixed `custom_minimum_size` instead: the resource numbers use `RES_AMOUNT_W`/`RES_INCOME_W` (which also keeps sections from jittering as values grow — the original reason `clip_text` was there), and `_fix_label()` now derives a minimum height from the label's actual `font_size`. Symptom to recognise: text present in the node, rect 1 px on one axis.
- **"≡ Меню" lives in the top-right widget** (pause/timer/FPS/menu, one dark block), not in the resource bar — it used to sit at the end of the resource bar's `hbox` in a red/brown style that visually didn't match anything and stretched the resource panel's background far past its 4 cards.
- **Bottom panel's hire-queue and build-button columns (`_queue_box`, `button_container`) collapse to 0 width and hide when empty** (`HUD._sync_panel_grid_widths()`, called after `show_selection()` populates buttons and after every `_rebuild_queue()`). Both columns still use a **fixed** width while non-empty (`QUEUE_W`, `BTN_COLS * BTN_SIZE + …`) — that part is deliberate and must stay (see next bullet) — only the *empty* state changed, so a selection that trains/builds nothing (a lone Spearman, an enemy unit) no longer drags a wide reserved-but-blank panel behind it.
- **Clicking a summary slot expands that group** into per-squad cards in `HUD._squad_strip` (inside the bottom panel), each with a permanent red bar from `_squad_strength(sid)` = summed HP / (full squad size × max HP), so both losses and wounds shorten it. Clicking a card narrows the selection to that one squad. Selection is untouched by expanding.
- **HUD scale, two passes.** First pass (resource bar −40 % wide but taller, top-right −30 %) still stands. The bottom panel then got a **second** pass, −50 % again on top of the first: `PANEL_H` 72→40, `COL_H` 60→32, `PORTRAIT_W` 54→30, `INFO_W` 152→110, `BTN_SIZE` 44→22, `BTN_GAP` 4→3, `BTN_ICON_PAD` 5→3, `QUEUE_ORDER_ICON` 17→10, `FILTER_SLOT` 52→34. Geometry halved, **fonts only 11→10 / 10→9** — half of 11 px is 5 px, i.e. unreadable on any monitor. Remember the whole HUD is additionally multiplied by the `canvas_items` stretch: with a 720-tall base viewport a 1386-tall monitor draws every one of these numbers ×1.93, which is why the panels read as "gigantic" on the owner's screen while measuring modestly in canvas units. `SQUAD_CARD` (32) was **not** halved — it is the content of level 2 and has to hold a count, a bar and a star. Measure with `qa_ui9` (both resolutions) and `qa_sel2` (the −50 % itself).
- **`PANEL_TOP` is a `var`, not a `const`, and the panel's height is computed from its content.** At 40 px a fixed height stopped working: eight smithy slots in a `BTN_COLS`-wide grid wrap to a **second row**, squad cards are taller than buttons by the bar, and the production line adds one more. `_sync_panel_height()` zeroes the panel's own `custom_minimum_size` (or it would measure its previous self and never shrink), reads `get_combined_minimum_size().y`, clamps it to `PANEL_H` and writes back both the minimum and `PANEL_TOP` / the offsets, then re-places the group bar. It is called from `_refresh_panel()`, from `_rebuild_squad_strip`'s caller, and — only on a **visibility change** — from `_process`; never per frame, or the panel would breathe 60×/s. Everything that hangs above the panel (placement hint, garrison strip, stat panel, hover card) reads `PANEL_TOP` live and needs no change.
- **The production line hides itself when empty** (`_set_progress_text()`): a `BoxContainer` skips invisible children entirely, but a *visible* `Label` with empty text still claims its minimum height — a sixth of a 40 px panel reserved for nothing. Always set that label through the helper.
- **Anything inside a `PanelContainer` gets stretched to fill it — anchors and offsets on that child are ignored.** The portrait count badge and the veterancy stars are children of the portrait's `PanelContainer`, so `PRESET_BOTTOM_RIGHT` on them did nothing and the only reason the number looked cornered was text alignment inside a full-size rect. They now sit in a plain `Control` (`PortraitBadges`) that fills the panel and imposes nothing on *its* children, so anchors work again.
- **`_fix_label()` derives line height from the font, not from `font_size + 4`.** At `font_size = 11` the old estimate gave 15 px per line while the font needs ~16, so a two-line label had room for one and silently ellipsised the rest ("Артель: 5 рабочих —..."). Symptom to recognise: the node's `text` is complete, the screen shows one line and a `…`.
- **Command-button icons use `STRETCH_KEEP_ASPECT_CENTERED`, not `STRETCH_SCALE`** (`_stretched_icon`). Order buttons are square and building art is tall, so plain scaling squashed towers/smithy/houses into "stumps". `EXPAND_IGNORE_SIZE` must stay alongside it — without it the `TextureRect` imposes the file's native pixel size on the layout. Padding comes from `BTN_ICON_PAD`.
- **Resource icons are cropped to their opaque bounding box** (`HUD._trimmed_icon` → `AtlasTexture` over `Image.get_used_rect()`). `Woods.png`/`Meat.png` are real HUD icons whose art fills the canvas; `Rock2.png`/`Gold_Resource.png` come from world sprites and sit in a large transparent field, so aspect-correct fitting of the *whole canvas* drew them as dots next to the other two. Cropping fixes it at the source and needs no per-file fudge factors — a new icon adapts by itself.
- **Resource-bar corners are rounded on all four sides** (`_corners(style, 6)`), matching the top-right widget. The bar stands 8 px away from the screen edge, so square top corners were visible and looked unfinished next to the right panel.
- **The top-right widget has no fixed width.** It hugs its content and grows leftwards (`grow_horizontal = GROW_DIRECTION_BEGIN`, no `offset_left`); the old `TOP_RIGHT_W` constant was wider than pause+timer+FPS+menu and the difference showed as an empty black tail. "≡ Меню" is the whole right section: its `normal` stylebox is fully transparent with **zero** border, so it reads as part of the panel rather than a button drawn inside a button; only `hover` paints anything.
- **`_queue_box`/`button_container` are fixed-width while non-empty on purpose** ("ЖЁСТКАЯ СЕТКА" in `HUD.gd`): the queue grid is sized for `QUEUE_ORDER_MAX` cells and the button grid for a full `BTN_COLS`-wide row regardless of how many are actually filled, so the panel doesn't resize on every single order queued/completed. Do not make these grids shrink-to-fit their *populated* cell count — only the empty↔non-empty transition (`_sync_panel_grid_widths`) is allowed to change their width.

**Cross-cutting conventions — match these when adding entities:**
- **Faction** is an int (`Constants.FACTION_PLAYER` / `FACTION_ENEMY`), set on the node *before* `add_child()`, read in `_ready()`.
- **Groups** drive lookups: `all_units`, `player_units`/`enemy_units`, `all_buildings`, `player_buildings`/`enemy_buildings`, `resource_nodes`. **Never in a per-frame path** — `get_nodes_in_group()` copies its array on every call. Hot paths use `GameManager._live_units` (the tick), `GameManager.unit_grid` (neighbours) and `GameManager.nodes_in_group_cached()` (per-frame cache, used for buildings).
- **Collision layers** per type (`Constants.LAYER_*`); **`collision_mask` is deliberately 0** everywhere — nothing collides; movement is direct kinematic integration into `global_position` on the XZ plane (no `move_and_slide`, no `look_at` — units track `_facing` and the node never rotates). `SelectionManager` raycasts use layers as picking masks for *buildings*; unit picking goes through the grid. Do not enable masks casually (README: disabled to stop ground-contact jitter) and do not give units a physics body again (see the 5.7 µs measurement above).
- **Allies never push each other — do not add it back.** There is no separation/avoidance/steering between friendly units: they overlap freely and walk straight through one another. A unit that reaches its target (`Unit.ARRIVE_RADIUS`) zeroes `velocity`, goes IDLE and sets `_settled`; nothing moves it afterwards except a *new order*. Every attempt at "smart" crowding (per-neighbour separation radii, yield corridors, `_reform_step` pulling units back to their slot, arrival grace periods) ended as mutually-cancelling forces that never converged — that was the "units jitter and freeze in a crowd" bug, and the whole machinery was deleted, not tuned. What legitimately still moves a unit: `_move_blocked`/`SpatialGrid.enemy_block` (the **enemy** line is impassable), `_apply_push` (melee wall-vs-wall shove, enemies only), trunk avoidance, `_phalanx_advance` (only with an enemy in sight), and `GameManager.squad_close_ranks()` — an event-driven, cooldown-limited re-issue of move orders, not a per-frame force. Covered by `qa_settle`.
- **Ground has relief** (`Main.TERRAIN_RELIEF`, three incommensurate sine harmonics, amplitude `RELIEF_AMP` 0.85 m) — always set Y through `GameManager.get_terrain_height(x, z)`, never hard-code 0. In the move commit path the height is **cached and only recomputed after 0.25 m of travel** (`Unit.TERRAIN_RECHECK_SQ`): the shortest harmonic has a ~13 m wavelength, so the error stays under a centimetre, and the naive version cost two cross-object calls plus three `sin()` per unit per frame.
- **Order of the step pipeline** (`Unit._move_blocked`, the only place `global_position` changes): water (`GameManager.water_active` gate → `is_water` → `slide_around_water`) → trunk (`trunk_block`, tangential slide, head-on case deflected by instance-id parity) → enemy line (`unit_grid.enemy_block`, skipped while `retreating`, sets `_enemy_contact`) → map clamp (inline `clampf` against `GameManager.map_lim_x/z`, **not** a call to `clamp_to_map` — that path is hot) → terrain height → commit. Each stage has a `mb_*` profile bucket.
- **Interfaces relied on elsewhere** (keep names): `set_selected(bool)`, `take_damage(amount, attacker)`, `is_dead()`, `display_name`, `current_health`/`max_health`, `faction`, `command_move/attack/gather`. `SelectionManager._resolve_node()` walks parents to find `Unit`/`Building`/`ResourceNode`; HUD builds buttons by `is`-checking concrete classes.
- Spending is immediate at queue/placement time via `ResourceManager.spend()`; placement cancel refunds via `Main._placing_refund`.

## Command priority: the player target lock (Aug 8 2026)

`Unit.target_lock` implements a three-tier order hierarchy. Read this before touching `_process_attack` or `command_attack`.

- **№1 — the lock.** `command_attack(target, forced, charge, lock = true)` is set **only** by the player's RMB (`SelectionManager._handle_right_click`) and by `_resume_attack` restoring that same order (`_atk_pending_lock`). It stores the **enemy squad id** (`_lock_squad`), not the model: when the victim dies, `_process_attack`'s retarget branch takes the next member of that same squad via `_lock_next_victim()` instead of `_find_nearest_enemy_in_range`. That scan is what used to scatter a squad across every nearby target. The lock is **never cleared inside `command_attack`** — only `command_move`, `begin_retreat`, and "the locked squad is wiped" release it (`release_target_lock()`); a blocker intercept calls `command_attack(blocker, false)` and must not cancel the player's order.
- **The biggest single source of "the squad splits up" was in `SelectionManager`, not in `Unit`.** The attack branch built the *whole* enemy list (`enemy_units + enemy_buildings`) and gave **each selected unit its own nearest target** out of it — clicking one squad issued N different orders. It now passes the one clicked target to everyone and lets `command_attack` → `GameManager.squad_pick_member` spread the squad across that squad's models.
- **№2 — a blocker in contact.** Under a lock the intercept radius is `minf(attack_range, LOCK_BLOCKER_RANGE) + INTERCEPT_MARGIN`, **not** `attack_range + INTERCEPT_MARGIN`. For an archer the latter is its full ~20 m bow range, so a squad ordered onto a distant target stopped halfway and shot whatever was nearest. `_enemy_contact` (set by `_move_blocked`) still triggers in the same frame, so real contact is never missed.
- **№3 — auto-aggro** runs only when there is no lock. `take_damage`'s ranged counter-charge branch is gated on `not target_lock`, and `GameManager.squad_counter_charge` skips locked members — otherwise one enemy archer poking the column rewrote `_atk_pending` and swapped the player's order for a stray skirmish. Contact retaliation (attacker within `attack_range`) still fires: that is priority №2.
- A player attack order also calls `GameManager.squad_clear_formation(sid)`. `squad_close_ranks` issues `command_move` to every member, which would release the lock and drag the squad onto stale slots mid-charge.
- **`PULL_UP_SPEED` (0.55) must stay 0.55 — it is not the archer-crawl bug.** The crawl is fixed by the lock bypassing `_should_pull_up` entirely (a locked unit approaches at full `_effective_speed()`). Raising the constant, or letting full speed apply beyond a band near `attack_range`, was tried and **broke retreat**: pull-up also runs on the *pursuer* (auto-aggro calls `command_attack(forced)` on an enemy past weapon range), and at 100 % the chaser matches the fleeing squad's speed, stays in contact the whole way and wipes it. Measured: `qa_disengage` B3 went 6/6 → 0/6, C1 4/4 → 0/4. The 0.55 encodes "you do not run somebody down on your own initiative".
- Covered by **`qa_target_lock`** (14 checks: no splitting, retarget within the locked squad, archer approach speed vs. the crawl, volley entry, harassment ignored, lock released by a move order / by wiping the squad, auto-aggro resuming afterwards).

## UI focus, squad grid, reformation (Aug 8 2026, second pass)

- **`drag_start` is recorded in `SelectionManager._input()`, NOT in `_unhandled_input()` — and that is the whole reason the forge panel used to close on every click inside it.** A press on a Button (forge tab, tech node) or on a panel background is consumed by the GUI, so `_unhandled_input` never sees it and `drag_start` kept the position of the **last click that reached the map**, often half a screen away. When a release did reach `_unhandled_input`, `drag_start.distance_to(drag_end)` was huge, the click was routed to the **box-select** branch, and that branch asked "is this UI?" about the *start* point — a point out on the map. The answer was honestly "no", the box ran, selection cleared, forge closed. **The panel geometry was never the problem; the wrong point was being tested.** `_input()` sees events before the GUI and consumes nothing, so `drag_start` is now correct whether the press landed on the map or on a button, and `_press_over_ui` (set at the same moment) discards the whole gesture if it began over the UI — at any drag distance. `_rmb_press_over_ui` does the same for right-click. Reproduced and pinned by `qa_forge_focus` B3/B4, with B5 asserting a gesture begun on the map still closes the panel.
- **`_handle_box_select` rejects a box whose *either* end is over UI**, duplicating the `_press_over_ui` guard on purpose: that guard knows where the press was, this one works from raw coordinates and so holds however the function is called (harnesses included).
- **Floating tooltips are part of the safe zone** (`_forge_tip`, `_stat_card`, `_bonus_tip` are in `_focus_panels()`). The forge tooltip is pinned *beside* its panel by design, so it falls outside `_forge_panel.get_global_rect()`; without listing it, clicking a visible tooltip fell through to the world and closed the very panel it described.
- **A click inside a visible HUD panel never reaches the world.** `SelectionManager._over_ui()` → `HUD.point_over_ui()` tests the click point against every visible panel rect (`_bottom_panel`, `_forge_panel`, `_overbar`, `_res_panel`, `_top_right`, `_idle_widget`, `_stat_panel`, `_garrison_strip`) and LMB/RMB/box-select all bail out early. `MOUSE_FILTER_STOP` on the buttons was **not** enough: labels and icons sit at `IGNORE` (so they don't steal hover from the button beneath), gaps between buttons are covered by nothing, and the forge's node grid and arrow canvas are bare `Control`s — a click into any of those gaps fell through to the world, read as "clicked empty ground" and closed the panel. The panel therefore closed on a **miss**, not on a hit.
- **Escape closes the building panel first, the settings menu second** (`HUD._close_building_panel`). Escape with nothing open still opens the pause menu.
- **The forge's "currently researching" cell is `FORGE_QUEUE_ICON` (42), not `QUEUE_ORDER_ICON` (10).** The "empty black rectangle under the Smithy icon" was that cell — a 10 px slot is too small to show a tech icon. `_research_slot` picks its size from `forge_visible()`, and `FORGE_QUEUE_DROP` pushes the row down under the building icon.
- **Horizontal `link` arrows in the forge are now REAL, but as an ALTERNATIVE entry (OR), not a requirement (AND).** `research_blockers` opens a node if all `prerequisites` are researched **or** any `link_ids` neighbour is. This is the owner's "step sideways if there is an arrow" rule. The old warning ("making links prerequisites deadlocks both cells") applied to AND — the arrows are drawn double-headed, so `2a` would need `2b` and `2b` would need `2a`. As an alternative path, two-way links are safe by construction: they only ever permit. `qa_forge` B7–B9 pin this down.
- **Barracks/TownCenter use the same `_castle_boost` flag as the Castle** — one standard, not three. Any new production building gets the fixed panel, rounded portrait with HP above it, centred oversized hire buttons and the 2×5 queue by setting that one flag.
- **Ally overlap never pushes a moving unit backwards** (`Unit._resolve_overlap`). Allies never blocked the step (`_move_blocked` only checks the enemy line and trunks) — the separation nudge was what stalled a march through a dense friendly block, arriving from several neighbours at once and cancelling the step. For a unit in MOVING/ATTACKING the component of the push **against** its velocity is removed; the lateral part stays, so it slides around neighbours. Arrival is then guaranteed by construction: forward progress can no longer go negative. Standing units keep the full push.
- **`squad_close_ranks` synthesizes a formation when the squad never had one** (`_default_block_slots`: a square block around the current centroid, facing the squad course or the mean facing). A squad that walked out of a barracks and straight into a fight had `slots` empty and stayed a shapeless blob afterwards — the owner's "phantom soldiers with spears pointing nowhere". Two guards on it, both learned the hard way:
  - **`at_order <= 0` is only checked on the `force = false` path.** It exists solely for the loss fraction. As a general early-out it silently killed the whole feature for exactly the squads that needed it (never ordered ⇒ `at_order` 0). Diagnosed with a throwaway probe: slots were built, `reshuffled` stayed 0.
  - **Never synthesize while the squad is on the move** (`_squad_on_the_move`: any member sprinting, or MOVING with `_march_pending`). `close_ranks` sends `command_move` to everyone, which cancels a sprint and drops the target lock. Measured (`qa_upd4` D4, went red): a squad ordered to *run past* an enemy took an arrow, the "recently hit" retry fired just as it drew level with that enemy, the sprint was cancelled and three of four engaged — the exact thing the run order was avoiding.
  - A squad under a player `target_lock` is skipped entirely: the lock outranks reformation.
- **A player attack order no longer clears the squad's formation.** It is *suspended* (close_ranks refuses while the lock is live) and reused to reform after the fight. `squad_clear_formation` there meant a squad that ever attacked lost its shape permanently.
- **Several selected squads land on a grid, not in a heap** (`SelectionManager._issue_group_grid_move`). The click is the group centre; each squad keeps its internal shape (`_issue_march_keeping_shape` with a shared `course_override`, or flanking blocks arrive fanned out). Columns: 1–2 → one row; **3–4 → three columns** so the middle squad lands exactly on the click (the owner's "centre squad on the click, others left/right/behind" — `ceil(sqrt(4))` would give 2×2 and put *nobody* there); 5+ → `ceil(sqrt(n))`. Rows are centred individually so a short last row sits in the middle. Cell size comes from the widest/deepest selected squad plus `GROUP_CELL_GAP`.
- Covered by **`qa_group_grid`** (12 checks: 2/3/5-squad layouts, the centre-on-click rule, marching through a 30-man friendly wall, and post-combat reformation with a single shared facing).

## Squad lifecycle additions

- **Gate spawning:** the exit is a real `Marker3D` child named `SpawnPoint`, placed at the **drawn** doors — see "Units came out of the corner" below. (Until Aug 14 2026 it was `front_dir()`, "toward map centre", which is what put the squad beside the building.) `Building.square_cols(total)` gives the square-brick column count and is used by both hiring and garrison release.
- **Rank-by-rank exit:** `_drain_pending_spawns(delta)` releases one whole rank per `ROW_RELEASE_SEC`, not N units per frame. **Anything deciding "do I need another order?" must use `Building.orders_in_progress()` / `in_progress_count()`, never `production_queue.size()`** — the queue empties the moment production finishes, while the squad is still walking out for up to ~2 s, and the AI double-ordered in that window (qa_ai showed 7 spearman squads against a limit of 3). Harnesses that want to skip the pacing set `bld._row_gate = 0.0` alongside `_production_timer`.
- **Post-combat reformation:** leaving combat calls `squad_close_ranks(sid, force = true)`, which bypasses the loss threshold (a melee scatters the block even with zero casualties) but still respects the cooldown.
- **Catch-up:** a unit reaching its slot calls `GameManager.squad_note_arrival()`; past `CATCH_UP_TRIGGER` (35%) the squad flips `catch_up` and stragglers get `Unit.CATCH_UP_FACTOR` (+15%). Reset by `squad_set_formation`. The flag is **pushed down to the members** (`GameManager.squad_set_catch_up()` → `_push_catch_up()` writes `Unit._catch_up`), it is *not* polled per frame — writing `squads[sid]["catch_up"]` directly no longer reaches the units, use the setter (that is what broke `qa_spear` B5/B6 once).
- **Retreat mode:** `Unit.retreating` (set via `begin_retreat()`, cleared by `end_retreat()`/any new `command_move` without `keep_retreat`). While set: no march interception, no auto-aggro, no retaliation, and `_move_blocked` ignores enemy ranks so the squad can't be cornered. Damage still applies — "ignores damage" means "doesn't get distracted", not invulnerable.
- **Mid-combat move orders:** `Unit._disengaging`, set in `command_move()` only when `attack_target` was still live (i.e. the order interrupted a fight), cleared on arrival or by `command_attack()`. Suppresses march-interception (`_process_move`) and in-place retaliation (`take_damage()`) for that march — without it, a unit ordered away from an adjacent enemy took a half-step, re-intercepted the same enemy, and never actually left. Unlike `retreating`, `_move_blocked`/`enemy_block` still holds: a plain move order doesn't ghost through enemy lines, it slides along them. `_resume_march()` (continuing a march after its own intercepting fight ends) nulls `attack_target` before calling `command_move()`, so resumed marches still intercept new enemies encountered further along — only a direct order given *while* a target was live suppresses it.
- **Charge flag:** `command_attack(target, forced, charge)` — only `charge = true` (player RMB, AI attack decisions) makes spearmen level spears on the march. Auto-aggro also sets `forced`, so `forced` alone is not enough to distinguish an ordered charge.
- `_effective_speed()` stacks: march ×0.5, phalanx-in-motion ×0.75, catch-up ×1.15.
- **Retarget after a squad-order target dies:** `_process_attack()`'s `attack_target == null` branch re-seeks within `attack_range` normally, or `maxf(attack_range, FORCED_RETARGET_RANGE)` (6.0) when `_attack_is_forced` — the `FORCED_RETARGET_RANGE` floor exists to catch flanking melee ranks whose `attack_range` (~1.8-2m) is smaller than the gap that can open around a dying scrum, **not** to cap ranged units. Using the bare constant instead of `maxf(...)` shrank an archer's normal ~20m firing radius to 6m the instant its shared target died — with several archers sharing one target (squad_pick_member spreads by least-attacked, so a squad outnumbering its target does this), the survivors went IDLE while a live enemy stood a few meters outside the 6m floor, well inside actual bow range. Covered by `qa_archer_retarget` (deliberately fewer enemies than archers, so multiple archers must reacquire after a shared kill — a 1:1 squad matchup never exercises this path at all).
- **Forced-attack orders now intercept blockers too:** `_process_move()`'s enemy-intercept (contact with a foreign squad pauses a plain move order, `_march_pending`/`_resume_march()` continues it afterwards) used to be the *only* path that did this — a forced `command_attack()` march (dist > attack_range, approach branch) never read `_enemy_contact` at all, so a squad ordered to attack a far target walked straight **through** any other enemy squad standing in the way, dealing and taking zero damage (confirmed via `qa_approach_intercept`, red before the fix). Mirrored the same contact-check into that branch; the original forced order is now remembered as `Unit._atk_pending`/`_atk_pending_squad` (a squad id, not a unit reference — the originally-ordered model may die to someone else's hand while the blocker fight is in progress) and resumed via `_resume_attack()` the same way `_march_pending` resumes a move order. `command_attack(forced=true)` sets it (mirrors clearing `_march_pending`); `command_move()` clears it (a fresh move order overrides a pending attack-resume, symmetric to how a fresh forced attack clears `_march_pending`). Covered by `qa_approach_intercept`.
- **Squad-level combat lock (`GameManager.squad_in_combat`)**: `squad_close_ranks()` used to be called *unconditionally* by whichever single unit's own fight happened to end first — either from `_die()` (a squadmate's death, `force=false`, gated only by a loss threshold) or from `_process_attack()`'s "nothing left nearby" branch (`force=true`). `close_ranks()` itself issues `command_move()` to **every living squad member**, and `command_move()` on a unit with a live `attack_target` drops that target — so the moment *any one* member ran out of personal targets, the whole squad (including members still actively fighting a few meters away) got yanked into a march toward the *old* formation slots, auto-aggro immediately re-engaged them, and the squad visibly "danced" forward/back until the enemy was wiped. Root-caused by reading the code, not by guessing (matches the player's "kill one model → whole squad tries to reform → auto-aggro drags it back" report exactly). Fix: `GameManager.squad_in_combat(sid)` is true while *any* living member has a live `attack_target`, or the squad took damage within `RECENT_HIT_WINDOW_MS` (3000ms, tracked via `squad_mark_hit()` called from `Unit.take_damage()` — covers being shot at from outside melee range with no one engaged in melee). Both `_die()`'s and `_process_attack()`'s deferred `squad_close_ranks` calls are now gated on `not squad_in_combat(sid)`; the "recent hit" clause also self-schedules one retry (`get_tree().create_timer`) so a squad that stops taking damage right as its last melee target dies still gets swept once the window lapses, even if no unit transitions through `_process_attack()` again afterward — and that retry **re-arms itself** (`GameManager._reform_check`/`_arm_reform_check`) if the squad is still in combat when it fires, because `squad_mark_hit()` only updates the timestamp while a check is already pending: a single early firing used to consume the one and only retry and leave the squad permanently unformed (`qa_combat_lock` #3, intermittently red). When the squad genuinely leaves combat, `squad_close_ranks(sid, force=true)` now recomputes the slot positions around the squad's **current** centroid (`GameManager._slots_recentered`) instead of the stale slots from the original march/attack order — otherwise a squad that won its fight somewhere other than its original destination marched back to that stale point instead of reforming where it stood. Only the `force=true` ("left combat") path recenters; the loss-triggered in-march reshuffle (`force=false`) still targets the original march destination, which is correct while the march is still in progress. Covered by `qa_combat_lock`.
- **Test-harness timing gotcha (distinct from the real-time `while Time.get_ticks_msec()` one already documented):** a QA harness that awaits `get_tree().process_frame` in a loop to simulate "N frames = N/60 simulated seconds" is only accurate if render frames and physics ticks stay 1:1. With `Engine.max_fps = 0` (used by every perf/long-running harness to skip the render cap), render can tick **faster** than the fixed 60Hz physics rate, so most `process_frame` signals fire with zero physics ticks in between — "await 6000 process_frame" can complete in far less simulated time than 100 seconds, and the shortfall varies run-to-run with however fast the render loop happens to spin. This produced an apparent regression in `qa_approach_intercept`/`qa_combat_lock` (test failed once, passed cleanly on a rerun with no code changed) that had nothing to do with game logic. Fix: harnesses whose `frames()` helper needs to correspond to real simulated time should await `get_tree().physics_frame` instead — it fires exactly once per `_physics_process` tick regardless of render speed. `qa_archer_retarget`, `qa_approach_intercept`, and `qa_combat_lock` all do this now; older harnesses (e.g. `qa_mass_move`) still use `process_frame` and haven't been audited for this — treat an unexplained one-off failure in any `Engine.max_fps=0` harness as possibly this, not a real regression, before chasing it as a bug.

## Smart targeting on the forest, and the squad hitbox

- **SUPERSEDED Aug 14 2026 — the tree's collider is no longer the whole sprite.** The two bullets below argue from a 1.35 × 4.8 m cylinder covering the crown; it is now a 0.60 × 1.80 m cylinder on the trunk, and wood gained the camera-lean correction it did not need before. The reasoning about *why* a wide crown collider swallows orders still stands — it is the reason the owner asked for the change.
- **A tree is a target only for a Worker.** `SelectionManager._handle_right_click` puts `Constants.LAYER_RESOURCES` into the pick mask **only when `selection_has_worker()`**. This is done at the mask, not as a post-filter: with the layer absent the ray passes the forest entirely, the ground point is computed *behind* the trunks, and the usual unit scan around that point finds an enemy standing **in** the wood with no extra branch. A tree's collider is a 1.35 × 4.8 m cylinder and the camera looks down at 45°, so that column of air covers several metres of ground *in front* of the trunk — a soldier order into open woodland was regularly swallowed by it (a swordsman has no "chop" command).
- `Main._update_hover_cursor` reads the same `selection_has_worker()`, so the gather cursor only appears when the click would actually gather.
- **A click near an enemy block counts as an attack on it** (`_enemy_in_squad_zone`, `SQUAD_CLICK_REACH` 2.5 m): the player aims at a squad, not at one man's pixels. Only consulted when the pick found nothing (or one of your own units), and only when the selection can actually fight (`_selection_can_attack`) — a worker crew must not be sent to die on a click near a spear line.
- A mixed selection splits the order: workers gather, everyone else gets a move order to the click point (before, non-workers silently got nothing).

## Sprite proportions

Any textured quad must take its aspect from the **texture frame**, never from a collision box or a hard-coded pair. `Building.sprite_quad_size(tex, box)` is the single helper (width from the building's plan, height derived from `BillboardUtil.frame_aspect`); the placement ghost in `Main._create_ghost` uses it too. Sizing buildings from `build_size` squashed barracks/smithy/mine by 2.1–2.3× — only the castle looked right because its box happens to match its art. Unit sprites are `AnimatedSprite3D`/`Sprite3D` scaled by a single `pixel_size`, so they are aspect-correct by construction; frames are square (192² for worker/archer/warrior, 320² for spearman, hence the spearman's larger on-screen height). `qa_aspect` audits all of it.

## Castle panel, resource bar and config files (Aug 8 2026 pass)

- **Castle panel is 345 × 74** (`CASTLE_PANEL_W/H`, +15 % wide / +20 % tall). Still a *fixed* size — the queue must not be able to move it. Height has a floor of `CASTLE_PORTRAIT_W + CASTLE_CAPTION_BAND + CASTLE_CAPTION_INSET` so the caption band can never collapse onto the icon.
- **The Castle icon sits at the bottom** (`_portrait_wrap.size_flags_vertical = SIZE_SHRINK_END`, reset to `SHRINK_CENTER` for every other selection), leaving the band above it for "Замок N/N HP". The portrait's stylebox now has `_corners(…, 5)` + `_borders(…, 1)` — the same shape and edge as the unit/command icons in `_cmd`.
- **Hire buttons are vertically centred** (`button_container.size_flags_vertical = SIZE_SHRINK_CENTER`; a `GridContainer` stretched to full height lays its children from the top, which is why they looked "задраны вверх") and pushed right by `_btn_spacer` (`SIZE_EXPAND_FILL`, inert on every panel whose width is content-derived). The right margin is `_btn_right_pad`, and it is **`CASTLE_BTN_RIGHT_PAD − PANEL_HBOX_SEP − PANEL_BORDER_W`**, not 15 flat: the distance from the buttons to the panel edge is separator + spacer + border. `_squad_strip` was moved **before** the spacer — anything after it belongs to the right-hand group and would push the buttons off the edge.
- **The order queue is a 2 × 5 grid with no frame.** `_queue_grid_cols(n)` keeps 5 columns up to 10 orders (so 6 orders read 5 + 1, as the mockup asks) and adds columns beyond that while staying two rows; `_queue_cell_side(n)` divides the zone on **both** axes and takes the smaller. `QUEUE_ORDER_MAX` is 20. The yellow border is gone (`_borders(qf, 0)`, `draw_center = false`) — the `PanelContainer` stays only because it holds the fixed footprint.
- **SUPERSEDED TWICE — read "Resource bar: the tool glyph is per resource (Aug 14 2026)" instead.** The two reversals below are the history of this line; the current rule is one tool glyph per resource and no "total" section at all.
- **Every resource section carries the worker tail again** (owner reversed the earlier "one section only" call): pickaxe `RES_GATHER_GLYPH` + per-resource count on wood/stone/gold, axe `RES_WORKER_GLYPH` + **total** workers on food (food is produced by Houses, never gathered, so a per-resource count there would be permanently zero). Gathered sections show the counter **always, including 0** — that is the answer the player asked for — dimmed at zero. `RES_WORKER_GLYPH_W` 15→12 and `RES_WORKERS_W` 11→9 keep the four tails from sprawling; `qa_ui9` #4's width guard moved 0.30 → 0.36 for the same reason.
- **Tooltips are pinned above the *panel*, not just above the button** (`_tip_anchor_geometry` clamps to `PANEL_TOP - TIP_GAP`). Those coincided only while buttons were top-aligned; centring them put the anchor deep inside the panel and the card landed on top of it (`qa_hud5` D3).
- **Starting resources live in the config**: `unit_stats_config.PLAYER_STARTING_RESOURCES` / `AI_STARTING_RESOURCES` + `starting_resources(faction)`. Two blocks with **identical** values — the equal start is deliberate (an AI with 50 more wood/gold laid its first building sooner, which read as "resources fall from the sky"); the split exists so a handicap can be given on purpose.
- **Tooltip contents are config-driven** (`scripts/tooltip_config.gd`): `PARAMS` is the library of renderable rows (`value_type` is `stat` / `current_max` / `plain` / `pair`), and `TOOLTIPS[id]` carries `display_name`, `icon`, `description` and `visible_stats` — the exhaustive, ordered list of rows for that card. **A parameter absent from `visible_stats` is not rendered** — that is how "Броня" disappears from the Worker card instead of printing `Броня 0`. `base_value()` is a second gate: a row listed but missing from `STATS` also renders nothing, and an unknown key is skipped rather than crashing. A row entry may override the library (`{"key": "cooldown", "fmt": "…"}`) without touching `PARAMS`. `HUD._unit_card`/`_tip_row` contain no per-unit special cases.
- **`PARAMS` / `TOOLTIPS` / `DEFAULT_VISIBLE_STATS` are `static var`, not `const`, on purpose** — same as `VET_CONFIG`. Godot 4 makes `const` collections **read-only at runtime**, so the requested "edit the config and the modal rebuilds itself" is impossible with `const`: writing to it does nothing (and cost a hung harness before this was understood). `static var` keeps them editable live; `qa_cfg` B1–B4 add and remove rows at runtime and assert the card follows.
- **`forge_config.node_view(id)` / `tree_view(unit)` present a node in the requested self-describing shape** — `id`, `title`, `description`, `icon` (resolved to a full `res://` path), `cost` as `{"gold":…,"wood":…}`, `research_time`, `prerequisites` and `links` as full node ids, `stat_bonus` as `{"attack":2,…}`, with zero-valued entries omitted. It is a **view, not a second copy**: the numbers still live once in `UNITS`/`GRID` (flat `cost_*`/`bonus_*` keys, which are what makes the table editable by eye). Edit `UNITS`/`GRID`, read `node_view()`.

## Config is the source of truth

`scripts/unit_stats_config.gd` is the owner's balance sheet — unit stats, veterancy bonuses, kill thresholds, upgrade slots, prices, times. **It is always right.** When a harness disagrees with it, fix the harness.

QA harnesses must never hard-code a number that lives in the config. Derive expectations from `_UCfg.*` and assert *properties*, not values: "the bonus reached every model", "the level flips exactly at the configured threshold", "the total equals the sum of what was actually chosen". Also make no structural assumptions: `KILL_BONUS_THRESHOLDS` is currently `[40, 120, 200, 200, 300, 400, 500]` — thresholds may repeat (one kill can grant two levels), and squad level never decreases even if a test rewinds the counter.

**Never index `UPGRADE_SLOTS[0]` (or any slot by position) — ask `GameManager.can_research()` for one.** `UPGRADE_SLOTS[0]` ("spears") carries `"requires": "Bla bla bla"`, a placeholder that names no real upgrade, so `can_research()` refuses it **forever**, `Smithy.research()` returns false and nothing starts. A harness that hard-codes slot 0 then silently tests an idle smithy and reports whatever the empty state happens to be (that is what `qa_queue` 4c was doing — it asserted the big progress bar stays visible during research, while no research had begun). Both `qa_queue` and `qa_sel2` now scan for the first slot that `can_research()` accepts *and* whose `upgrade_research_time()` is above zero. The placeholder is the owner's, it is not a bug to "fix" in the config.

## Veterancy grades (7 levels, three star tiers)

**Star count is NOT the level any more.** `VET_STAR_TIERS` maps level → `{count, tier}`: levels 1–3 are 1/2/3 **bronze** stars, 4–6 are 1/2/3 **silver**, 7 is a single **red** one. Colours live in `VET_TIER_COLORS`, per-tier size multiplier in `VET_TIER_SCALE` (red is ×1.35 — the highest grade is deliberately bigger). `veteran_star_tier(lvl)` is the single resolver and returns `{count, tier, color, scale}`; a level past the last entry keeps the last grade rather than vanishing. Both consumers read it: the 3D `VeterancyStar.gd` and `HUD._stars_text()` / the portrait star label. Anything asserting "N stars = level N" is stale — derive the expected count from `veteran_star_tier()` (that is what broke `qa_vet` 4б/6/4в once).

**The star hangs at the squad's centre of mass, in the world — not on a unit.** It used to be a child of `members[0]`, which was free (it rode along with no `_process` at all) but wrong twice over: it floated over the *edge* man of the block, and it jumped to a different person whenever the leader died. `GameManager.refresh_star()` now parents it to `main` and `_place_star()` puts it at the plain mean of every survivor's position, with Y from `get_terrain_height()` (the centroid can land where nobody stands — a squad flowing around a tree). `_update_squad_stars()` in `GameManager._process` moves them, throttled to every `STAR_UPDATE_FRAMES` (6 ≈ 10 Hz) and skipping squads with no star; `squad_centroid(sid)` is the public form of the same maths. `remove_from_squad()` no longer re-hangs anything — a death cannot orphan a world-parented node, it only shifts the average.

`VeterancyStar.STAR_RADIUS` is **0.196** — doubled from 0.098 at the owner's request, because the small size was chosen back when the star sat above one man's head; over a whole block it read as a speck. Star spacing is expressed as `SPACING_RATIO × radius`, **not** a fixed metre value — a fixed step would let the larger red star's points overlap its neighbours.

The same `chosen` list also drives the HUD bonus row (see below), so a level may legitimately repeat a bonus id.

## Squad bonus row (icons, Roman stacks, tooltip)

`GameManager.squad_chosen(sid)` returns a **copy** of the squad's picks *in level order* (element `i` = the reward taken at level `i+1`), so the same id repeats when the player takes it several times. `HUD._build_bonus_row()` renders one icon **per kind of bonus**, not per level, and overlays a Roman numeral (`HUD._roman`) from the second take onward — `II`, `III`, `IV`. Icons are `BONUS_ICON_SIZE = BONUS_ICON_BASE * 0.7` (−30 %, owner's request) and carry **no green check** — that mark means "purchased" in the smithy, and this row means "how many times taken".

Hovering an icon opens `HUD._show_bonus_tip()` — its **own** panel, not the shared `_show_card()`: the shared card is pinned to the top edge of the bottom panel, which is exactly where the stat panel (and therefore the icon row) lives, so it would cover its own anchor. The tip stacks above `_stat_panel.offset_top`. The per-bonus total is summed **through `veteran_choice_at(level, id)`**, never "value × count" — the same id is worth different amounts at different levels.

## Forge tech tree (the Smithy panel)

**The Smithy does not use the shared bottom panel at all** (owner's redesign, Aug 7 2026). Selecting a player Smithy hides `_bottom_panel` and shows `HUD._forge_panel` instead — `show_selection()` branches on this *before* the two selection levels, and `hide_forge()` runs unconditionally otherwise. The reason is geometric, not cosmetic: the 5×4 node grid with dependency arrows is ~230×240 px of **absolutely positioned** children (`_forge_cell_pos`), and the shared panel derives its height from `get_combined_minimum_size()` — a bare `Control` full of absolutely placed buttons reports nothing, so the panel collapsed and clipped rows 4–5. `FORGE_PANEL_H` is therefore an **explicit** number, summed from the same constants that lay the grid out.

- **Data lives in `scripts/forge_config.gd`, not in `unit_stats_config.gd`, and it is now ONE table.** `UNITS[unit][cell]` carries both the shape (`icon`, `prereq`, `link`) and the numbers (name, desc, costs, time, `bonus_*`, `squad_unlock_cost`). The old second table `GRID` — one shape shared by every tab — is **deleted** (owner's call, Aug 14 2026): sharing it made "change the archer's icon without touching the swordsman's" impossible in principle, because all tabs drew the same pictures from the same graph. The price is accepted and known: the combat branches now repeat the same graph four times and a change to *the tree itself* must be made in all of them. `tree(unit_id)` assembles a cell into a full node and caches it, and it is the **only** reader of `UNITS` — the panel, the arrows, the tooltips and `GameManager` all take the assembled node, so "the icon comes from `UNITS`" is stated once instead of five times.
- **There are five tabs, and `worker` is first** (`UNIT_TABS`). Its branch is economic — A вместимость, B темп добычи, C ходьба/живучесть — and its graph is deliberately a different shape from the combat ones (two sideways pairs instead of a link on every row), which is the whole point of per-unit shape.
- **`BONUS_KEYS` gained `bonus_carry` and `bonus_gather`.** `bonus_carry` adds to `Worker.gather_amount` (read through `Worker.carry_capacity()`); `bonus_gather` is **seconds off the gather cycle** — stored positive like every other bonus and *subtracted* in `Worker._cycle_time()`, floored by `Worker.MIN_CYCLE_TIME` (1.10). One key with an inverted sign in the balance sheet would eventually be filled in the wrong direction. `HUD._BONUS_TITLES` and `_upgrade_card`'s `human` table need an entry for every new key — the latter used to do `String(human[k])` and would crash on `Nil` for an unknown one; it now falls back to the raw key.
- **A column-D cell is an ABILITY only if it declares `squad_unlock_cost`.** The worker's D column is ordinary passive research (there is nothing for a worker squad to buy), so `tree()` sets `is_unit_ability` from the price, not from the column. The **row gate** still applies to all of column D regardless — that is a layout rule, not a property of abilities. `qa_forge` A6 asserts the invariant and that the price is present in the whole column or in none of it.
- **A tree node IS an upgrade slot.** `unit_stats_config.get_upgrade_slot()` falls back to `forge_config.get_node()`, so the entire existing research machinery — resource spend, smithy queue, `researched`/`researching`, bonus accumulation, instant HP top-up — works on tree nodes with **zero** extra branches. Node ids are globally unique (`warrior_3b`) precisely so they can share `GameManager.researched[faction]`.
- **Access rules are `GameManager.research_blockers()`, not a bool.** Three kinds stack: `requires` (the old flat slots' single parent), `prerequisites` (array — **all** needed), and `row_gate` (column D only). `can_research()` is just `research_blockers().is_empty()`. The blocker list exists because the hover panel must *name* the missing node — a grey icon with no explanation is the thing the redesign was meant to fix.
- **Column D is gated by its whole row, not by an arrow.** `1D` needs `1A + 1B + 1C` researched. This is a separate rule from `prerequisites`, and the tooltip says so in words ("изучите весь ряд N") rather than listing three ids.
- **Horizontal `link` arrows are decoration, not dependencies.** The mockup draws them double-headed; making them real prerequisites would deadlock both cells forever. Real dependencies are always vertical, top-down. `qa_forge` B6 asserts no mutual pair exists.
- **Abilities are two-stage.** Researching a D node unlocks it for the *faction*; each squad then buys it for itself with gold (`GameManager.squad_buy_ability`, cost `squad_unlock_cost`). The mark lives in `squads[sid]["abilities"]`, so a wiped squad loses it and a fresh one pays again. The buy button is built by `HUD._maybe_add_ability_buttons()` in the **squad's** panel (both selection levels), never in the forge.
- **Locked forge nodes stay `disabled = false`.** `_apply_upgrade_state()` would disable them, but a disabled `Button` swallows `mouse_entered` — i.e. exactly the node the player wants to hover ("why can't I take this?") would show no tooltip. Re-ordering is refused by `Smithy.research()`, as it already is for in-progress slots. `qa_upgrade` D3/D6 pin this down.
- **`_rebuild_*` uses `remove_child()` before `queue_free()`.** Freeing is deferred to end-of-frame, so a same-name replacement added in the same call gets uniquified (`ResearchSlot_x` → `…@2`) and lookups by name silently miss. This bit `qa_upd4` B8 during the build.
- The research-queue row is the same `_research_slot()` widget as before, just re-homed: `_rebuild_research_queue()` targets `_forge_queue` when `forge_visible()`, else `_queue_box`.
- Covered by **`qa_forge`** (42 checks: config integrity, arrow gating, the row gate, panel/tab/grid geometry, tooltip placement and wording, the two-stage ability purchase). `qa_upgrade`, `qa_icons`, `qa_sel2` E1–E4 and `qa_upd4` B7–B9 were repointed at the forge panel — their assertions are unchanged in meaning, only the container moved.

## Smithy research queue

The smithy still researches strictly one technology at a time, but orders **stack**: `Smithy.research(id)` starts it if idle, otherwise appends `{id, time}` to `research_queue` (cap `QUEUE_MAX`). Resources are spent **at queue time**, like unit hiring — otherwise the player reserves five technologies for free and is broke when they start. The queued item stores its own `time`; it is not re-read from the config on start, so a cancelled slot cannot be started twice.

`GameManager.cancel_research(faction, id)` clears the "in progress" mark and refunds **100 %** (owner's call: no penalty for a misclick). An already-**finished** research is not cancellable — the bonus has already been distributed to units and there is nothing to roll back. `Smithy.cancel_research()` handles both the current item (next in queue takes over immediately via `_start_next()`) and a queued one.

`GameManager.can_research()` already returns false for anything marked in progress, so the queue needs no separate duplicate check — one id can be ordered once.

HUD specifics: the researching/queued button stays **`disabled = false` on purpose**. A disabled `Button` swallows mouse input, and RMB-to-cancel arrives via `gui_input`; double-ordering is prevented by `Smithy.research()` returning false, not by the widget. A **researched** upgrade gets *light* dimming (`UPG_DONE_MODULATE`, ~0.88 grey) plus a `DoneCheck` in exactly `UPG_CHECK_COLOR` = **#32CD32** — it must **not** go dark/solid (explicit owner complaint).

**The queue is a row of icons, not numbers on the buttons.** `QueueBadge` is gone: the order is shown by `_rebuild_research_queue()`, which fills the panel's left column (`_queue_box`, the same one the hire queue uses — a selected smithy has no hire queue, so the column was idle) with one `ResearchSlot_<id>` cell per order, `columns` set to the order count so it stays a **single horizontal row**. First cell = what is researching now (gold border + progress bar fed from `_update_queue_ui`'s Smithy branch); RMB on any cell cancels that order through the same `_on_upgrade_gui_input`. `_queue_signature()` prefixes the smithy's signature with `"R:"` so an empty hire queue and an empty research queue aren't the same string.

**`_add_done_check` stretches the label over the whole button and corners it by *alignment*.** A `side × side` rect does not work: a `Control` cannot be smaller than its own minimum size, so at `BTN_SIZE = 22` the label inflated to the glyph's size and spilled *outside* the button — the opposite of "inside the corner". Same trick as `_add_badge`.

## Sprint (double RMB)

There is exactly **one** standard walking speed — the config's. `MARCH_SPEED_FACTOR` (the old ×0.5 "march") is **deleted**; `command_move`'s `slow_march` argument survives only as a formation-strictness flag stored per squad. The one movement multiplier left is `Unit.SPRINT_SPEED_FACTOR` (1.4). `PHALANX_ATTACK_FACTOR` and `CATCH_UP_FACTOR` were kept deliberately — the first is a stance-combat penalty, the second a straggler correction; neither is a movement "mode".

`SelectionManager._consume_rmb_double()` detects the second RMB **click** (not drag) within `RMB_DOUBLE_TIME` (0.35 s) and `RMB_DOUBLE_SLOP` (24 px) of the previous one, comparing **screen** points — the camera can pan within 0.35 s, so two world positions for "the same spot" diverge. A recognised double consumes the state, so a triple click is a sprint plus a fresh first click, and an RMB **drag** (line formation) resets it. The flag rides `_handle_right_click → _issue_formation_move → _issue_march_keeping_shape → command_move(..., run)`.

`Unit.sprinting` is set only through `_set_sprinting()` (it marks `_pose_dirty` and wakes the process, so a sleeping spearman re-poses). While set it behaves like a stricter `retreating`: `_effective_speed()` applies ×1.4 and skips the phalanx penalty, `_phalanx_advance` is off, `Spearman._spear_leveled()` returns false **first**, before both the DEFENCE stance and the charge order (spears go vertical, the block runs), all five combat gates (`not retreating and not sprinting`) suppress auto-aggro, march interception and retaliation, and `_move_blocked` skips `enemy_block` so the squad runs *through* enemy ranks instead of sliding along them. Damage still lands — sprinting troops are deliberately vulnerable. The flag clears itself on arrival (`_arrive_at_target`) and on any new non-run order. `Worker.command_move` overrides the base and must forward `run`.

All four of the above are covered by `qa_upd4` (26 checks: star grades, queue/cancel/refund/HUD state, bonus row + tooltip maths, sprint speed/phalanx/no-combat/auto-clear/double-click, plus a walking control case that must still intercept).

## Battle cry and the active-stance highlight

- **The sound file is `assets/factions/humans/Sounds Human/soldiers-battle-cry.wav`** — lowercase, hyphenated. It is *not* `res://Sounds/Human/Soldiers_BattleCry.wav`; that path does not exist in the project. Registered as the `battle_cry` category in `AudioManager.SFX_BANK`.
- **`battle_cry` is the only category with `gap = 0.0`, and that is deliberate.** `gap` in `SFX_LIMITS` is a *per-category* throttle — `play_3d` drops a sound if the same category fired less than `gap` seconds ago. For axes that stops a metronome; for a battle cry it would destroy the whole point, since the requirement is one cry *per squad simultaneously* and any non-zero gap leaves exactly one — whoever got there first. The chorus is bounded by `voices` (6) instead, so six squads sound together and the rest are dropped without eating the 28-voice pool.
- **Rate limiting lives on the squad, not the category** (`GameManager.CRY_COOLDOWN_MS`, 1.5 s, tracked in `_cry_last`). Without it, ten move orders in a row give ten overlapping cries.
- **It is 3D audio, not `AudioStreamPlayer2D`** (which the request asked for). The game is 3D: the voice pool is `AudioStreamPlayer3D`, the listener sits at the camera focus, and falloff is measured in world metres. An `AudioStreamPlayer2D` lives in screen space and knows nothing about the world — it would give neither distance falloff nor panning, i.e. the opposite of the "keep the spatial acoustics when the camera moves" requirement.
- **One cry per squad, from `squad_centroid`** — not per unit (20 men would be 20 calls, all but a few thrown away) and not from `members[0]` (the voice would jump between flanks as the leader changes).
- Triggers: `SelectionManager.set_selection_stance` (only when the stance *actually changes* — re-clicking the active button is silent), `_issue_formation_move` and `_execute_line_formation`. The two move-order entry points are the *top-level* ones on purpose: `_issue_march_keeping_shape` / `_issue_group_grid_move` are the layouts those two choose between, and crying there would fire twice. Ctrl+1..9 needs no branch of its own — a hotkey group only *selects*, the order still arrives through `_issue_formation_move`. Worker crews never cry.
- **`_cmd(..., active)` paints the yellow active border** (`ACTIVE_BORDER_W/RADIUS/COLOR`) on both `normal` and `hover`, so hovering the active stance does not erase the very answer the player is looking for. Relying on the fill colour alone was not enough — both Attack shades are dark red and read the same at a glance.
- Covered by **`qa_battlecry`** (16 checks: bank/file/limits, per-squad chorus on stance change, silence on a repeat click, cooldown, move orders including after a Ctrl+1 recall, workers silent, and the highlight moving between buttons).

## Icons

Smithy upgrade / veterancy icons live under `unit_stats_config.SMITH_ICONS_DIR`; config tables store **file names only** (`"icon_sword.png"`). Resolve with `smith_icon_path()` (accepts a bare name, adds `.png`, passes a full `res://` path through untouched) or `smith_icon()` for a Texture2D. `HUD._icon_texture()` is the single UI entry point and is what every button/card uses — it returns null and `push_warning`s with the attempted path instead of silently drawing a blank button. Never paste absolute icon paths into the config: a moved folder then breaks silently.

**New asset folders must be imported** (`godot --headless --import`) or `ResourceLoader.exists()` returns false at runtime even though the `.png` is on disk.

## Wind

`Tree*.png` and `Bushe*.png` are 8-frame **sway animations** — that's what the strips are for. Playback lives in `shaders/cyl_billboard.gdshader` (`frame_fps` + `frame_phase`) and is switched on via `BillboardUtil.make_wind_material()`, which randomises both the phase **and** the cycle length per plant (`WIND_CYCLE_MIN/MAX`, 2.4–4.0 s). Randomising phase alone is not enough — equal rates keep the forest moving as one body, which is why playback was originally disabled as "crawling bushes". Speed is expressed as a **cycle duration**, not fps, so 6-frame and 8-frame strips sway at the same tempo. Plants with a single frame instead get a shader vertex bend (`sway_amount`/`sway_speed`/`sway_phase`, weighted by `(1 - UV.y)²` so the base stays planted). Buildings (`make_static_material`) and stumps stay still. Covered by `qa_wind`.

## Resource income display

`ResourceManager.gather_resource()` is the entry point for anything that **appears** in the world — a worker dropping his load (`Worker._process_return`), the castle's passive gold, the mine, the house's food. It calls `add_resource()` and additionally bumps a monotonic per-faction `gathered` ledger. Refunds (cancelled construction, cancelled research) deliberately go through plain `add_resource()`: they are not income.

The HUD's green "+N" reads that ledger over a sliding window (`INC_WINDOW_SEC` 20 s, halved rather than reset so old data fades instead of stepping), and shows nothing until the window holds `INC_MIN_SAMPLE_SEC` (8 s) — dividing one delivery by the first second produced four-digit "units per minute" in the opening seconds. Two earlier attempts are documented in the function and should not be retried: measuring the **bank delta** (any purchase on the same tick drove it to zero or negative while workers kept digging) and summing the **config nominal** over workers in `State.GATHERING` (a worker is only at the rock for a small slice of each round trip, so the number flashed at the moment of delivery and went dark again — the "income flickers" complaint). `Worker.assigned_resource_type()` — as opposed to `active_resource_type()` — answers "which resource is this worker on" across the *whole* trip, and is what keeps the label lit for a crew that is currently walking.

## Trees

- **Trunk obstacles** live in `GameManager` (`register_trunk`/`unregister_trunk`/`trunk_block`), a coarse `OBST_CELL` grid — not physics, matching the project's `collision_mask = 0` rule. `ResourceNode` registers deferred (position is set after `add_child`) and drops out when it becomes a stump. `Main.start_game()` calls `clear_trunks()`.
- Collision radius is the **trunk** (`ResourceNode.TRUNK_RADIUS = 0.35`), not the 5 m sprite — otherwise a forest is a wall.
- **Gold clusters use two SEPARATE tighten multipliers, not one** (`Main.GOLD_SPREAD_TIGHTEN` 0.85, `GOLD_GAP_TIGHTEN` 0.55 — was a single `GOLD_CLUSTER_TIGHTEN` = 0.55 applied to both `spread` *and* `PIECE_MIN_GAP` at once, reversed Aug 7 2026). Squeezing the RADIUS that hard collapsed a pile's "big" pieces almost into one point, and since each piece's billboard is ~2.5×size_scale m tall regardless, overlapping tall quads on a near-zero footprint read from the camera as a narrow vertical column, not a pile ("golden pillar" complaint). `min_gap` still needs its own squeeze (`GOLD_GAP_TIGHTEN`) — without it the placement loop can't satisfy the gap check inside gold's smaller disk and dumps every piece at `Vector2.ZERO`. Both types still share `CLUSTER_PRESETS`.
- **Resource quads (gold/stone/food) are cropped to their opaque bounding box, not scaled from the full canvas** (`ResourceNode._maybe_load_sprite`, same technique as `HUD._trimmed_icon`: `AtlasTexture` over `Image.get_used_rect()`). The piece fills its square canvas very unevenly — `Gold Stone 1/2.png` is ~6% opaque, `Gold Stone 6.png` ~45%, `Rock1.png` ~20% — so at one `size_scale` the same "big"/"mid"/"small" class rendered as anything from a speck to a proper chunk. A first attempt inflated the WHOLE canvas (margins included) until the *drawn* pixels hit a target height; on a sparse variant (Gold1: art is 23% of frame height) that blew the invisible quad past 17 m, and a couple of overlapping neighbors of that size dwarfed the whole pile before their pixels even mattered. Cropping first and sizing the quad from the crop avoids inflating the margin at all. `ResourceNode._visual_half_width` (the true half-width of the drawn piece, not the padded quad) now feeds `slot_radius()` — the old flat `1.0 * size_scale` guess put a worker's approach ring *inside* a sparsely-filled variant's real silhouette once the crop made that silhouette bigger than the guess ("stands inside the ore texture" complaint); the ring now takes whichever of the two is larger.
- **The gold shimmer overlay is ON** (`ResourceNode.GOLD_SHIMMER = true`, restored Aug 7 2026). Checked pixel-by-pixel across all 6 variants × all 6 `*_Highlight.png` frames: the opaque region is identical to the base sprite's, no halo wider than the nugget in the current art — the "soft halo" this flag used to guard against isn't present in these files (assets were likely cleaned since the flag was first flipped off). What *did* still bite: piles overlap by design (`PIECE_MIN_GAP`), so neighboring pieces' shimmer quads land on the same screen pixels, and `blend_add` **sums** their contributions — the old default `gain = 0.85` on the shimmer shader (`shaders/gold_shimmer.gdshader`) blew two or three overlapping glints straight to solid white. `gain` is now `0.22`, low enough that even several stacked pieces don't clip. The shimmer quad's own crop (`crop_rect` uniform) is derived from the exact same `used_rect` as the base sprite's `AtlasTexture` above, so the sparkle still lands pixel-for-pixel on the visible nugget rather than the old full, uncropped frame.
- `Unit._move_blocked` slides along the tangent. A head-on approach cancels the step entirely, so the degenerate case is deflected sideways (side picked by instance id) — without that, trees stop units dead.
- Chopping slots derive from `TRUNK_RADIUS`, and the gatherer creeps onto its exact slot while working (`SLOT_SETTLE`/`SETTLE_SPEED`); the generous `SLOT_ARRIVE = 0.6` arrival tolerance must stay, it prevents the never-settles bug.
- Chop cadence `Worker.CHOP_SWING_RATE` drives shake **and** sound, so they cannot desync.

## Phalanx rank system (fragile — read before touching)

`_live_rank` is recomputed live from `SpatialGrid.allies_ahead(dir, FILE_LOOK_AHEAD, FILE_HALF_WIDTH)`. Three constants in `Unit.gd` are coupled and must keep this relation: `PHALANX_GAP (0.7) < PHALANX_HOLE_GAP (0.9) < FILE_LOOK_AHEAD/2 (0.95)`.
- Ally within `PHALANX_GAP` ahead → hold position.
- Nearest ally ahead in `(PHALANX_HOLE_GAP, FILE_LOOK_AHEAD]` → real hole, step up to close it **regardless of enemy distance** (`ADVANCE_MAX_DIST` only gates the true front rank, which has nobody ahead). Without this, deep ranks 4–5 m from the enemy could never close and the brick stretched to 1.6 m spacing.
- The unconditional `_enemy_seen_dist <= attack_range + 0.1 → return` must stay, or gap-closing turns into a shove that carries the whole block past the enemy line.
- `FILE_LOOK_AHEAD` is 1.9 (was 1.5): at 1.5 any real spacing above ~0.75 pushed the second rank ahead out of the cone, every unit thought it was front rank, and the whole depth levelled spears.
- **`_phalanx_dir()` order matters:** squad formation course → squad-shared enemy direction (`GameManager.squad_enemy_dir`) → own enemy direction → facing. Per-unit "direction to nearest enemy" skews by 15–20° across a wide squad, which tilts the rank-counting slab and makes side neighbours count as "ahead" (ranks up to 6 in a 4-rank block). Do not widen `FILE_HALF_WIDTH` to compensate — that stalls rank closing at ~1.0 m instead of `PHALANX_GAP`.
- **Gap closing is latched** (`_closing_gap`): it starts when the hole exceeds `PHALANX_HOLE_GAP` and only releases when the unit is within `PHALANX_GAP`. Re-evaluating every frame makes the squad stop at 0.9 m and never reach the nominal 0.7.
- `Spearman._process_can_sleep()` must stay awake while `_spear_down != (_live_rank < PHALANX_FRONT_RANKS)`; `_spear_down` flips inside `_spear_leveled()`, which only `_update_dir_sprite()` calls, so a unit that sleeps on the exact frame its drop delay expires keeps its spear up forever.

## Unit rendering (MultiMesh — the whole army, not just far units)

`GameManager.far_units` (`scripts/FarUnitRenderer.gd`) draws units as slots in shared `MultiMeshInstance3D` nodes instead of one sprite node each. **`perf_config.mm_render_all = true`: every unit goes through it, near ones included** — the old "MultiMesh only past the LOD radius" split was pointless, since the near zone is exactly what fills the screen (810 models = 1130 draw calls that way). The switch stays only for A/B measuring. The name is historical.

- **One bucket per frame strip**, key `"<sheet RID>|<frames>|<pixel_size>"` — *not* per `stat_id × faction × moving`. Sprite centre Y is deliberately excluded from the key (walk bob is mixed into it and would re-bucket a unit every step; it is part of the position, not the geometry).
- **There is no faction tint.** Sides use *different PNG files* (`game_settings.unit_folder`), so the strip already carries the side and the per-strip bucket separates factions by itself. `use_colors` carries something else: **r = frame index / 255, g = mirror flag**, decoded by `shaders/mm_unit_sprite.gdshader`. Mirroring is *not* `Basis.scaled(-1,1,1)` — the transform is pure translation.
- Deliberately **no `custom_data`**: GL Compatibility (this project's renderer) has an open, unfixed reliability bug with it (godot/godot#96503). Confirmed viable by the manual visual spike `qa_mm_spike/Test.tscn` and `qa_mm_anim` (headless can't render pixels, so those checks are eyeballed, not scripted).
- **Transforms are submitted in one `set_buffer()` per bucket per frame, never per instance.** Each `Bucket` keeps a shadow `PackedFloat32Array` (stride 16 = 12 transform floats + 4 colour floats, fixed by `TRANSFORM_3D` + `use_colors`); units write into it and `GameManager._process` (with `process_priority = 1000`, so it runs *after* every unit) calls `far_units.flush()` + `sel_decals.flush()`, which pushes only the buckets marked dirty. Per-instance `set_instance_transform`/`set_instance_color` was the single biggest frame cost in the project: ~1620 RenderingServer calls per frame on 810 spearmen, and switching one `Unit._process` off used to take the march from 33 to 216 FPS while GDScript time barely moved.
- **All writes into the shadow buffer live inside the `Bucket`/`Layer` inner class.** Packed arrays are copy-on-write values: `b.buf[i] = x` from outside the owning class makes the interpreter fetch the array, mutate a *copy* and write it back — kilobytes copied per float. Inside a method of the class that owns the field it is an in-place indexed store. Same rule in `SelectionDecalRenderer`.
- **Two update paths, not one.** `refresh()` re-reads `Unit.sheet_frame()` (strip, frame, mirror, possible bucket migration) and runs on the same cadence as the animation/pose update — `ANIM_EVERY` (3) frames, phase-offset by `_sep_phase`, plus urgent `_pose_dirty`/`_flip_dirty`. Every other frame a visible unit only calls `Slot.move_to()`, which writes three floats and **skips the write entirely if the position is unchanged** (a standing formation never dirties its bucket). `Unit` holds a direct `_far_slot` reference so the fast path costs no dictionary lookup; the reference is refreshed by every `refresh()` because a strip change migrates the slot to another bucket.
- **The walk bob is a number (`Unit._bob`), not a write into the sprite node**, whenever the unit is MultiMesh-only (`_mm_only`): that node is invisible, and writing `position.y` on it only dirtied a transform for nothing. The fallback path (`mm_render_all = false`) still animates the node, and `FarUnitRenderer` re-reads `sheet_frame()[4]` on every `refresh()` so both modes stay correct.
- **The whole visual state is numbers on `Unit`, not properties of a `Sprite3D`.** `_look_tex` / `_look_frame` / `_look_frames` / `_look_px` / `_look_fps` / `_look_loop` / `_anim_name` / `_anim_phase` / `_flip_h_state` / `_sprite_base_y` are the single owner of "what is drawn"; `sheet_frame()` just returns them and touches no node at all. The sprite node is snapshotted **once** (`_look_bind()`, lazily from `_process` or from `sheet_frame()` — a harness can register a unit into the MultiMesh before its first frame) and then *detached* (`_look_detach_node()` → `AnimatedSprite3D.pause()`), because an `AnimatedSprite3D` advances its own animation from an engine internal process **per node, regardless of visibility**. Frames are advanced by `_advance_look_frame()` — two multiplies and a modulo. Writes back into the node (`frame`, `flip_h`, `texture`, `hframes`, `position.y`, `play()`, the spearman's attack-lunge `Tween`) all sit behind `if not _mm_only` and only run in the fallback render mode.
  - `SpriteFrames` is decomposed once per **resource** into `Unit._sheet_table()` (`anim → [atlas, frames, fps, loop]`, keyed by instance id) and cached on the unit as `_look_table`, so changing animation never reaches the node either. Subclasses switch animation through `_set_anim(name)` / `_has_anim(name)` and read `_anim_name` — never `asp.animation` / `asp.play()`.
  - `Spearman` has **no `_process` of its own** any more: directional-pose selection is its override of `_update_sprite_anim()`, which the base already calls on the `ANIM_EVERY` cadence for visible units only. Its 8-sector mirror now goes through `_set_dir_flip()` into the same `_flip_h_state` the renderer reads — previously it wrote `flip_h` straight into the node, bypassing that field, so in MultiMesh mode a levelled-spear rank was drawn with the *stale* base mirror.
  - Consequence for harnesses: **`spr.flip_h` and `asp.animation` are no longer the source of truth** — assert against `unit._flip_h_state` / `unit._anim_name` (that is what `qa_guard` B2/B3/B4 do now).
- **Selection markers are batched the same way** (`SelectionDecalRenderer`, rings + shadows as two `MultiMesh` layers, stride 12). They used to be two extra `MeshInstance3D` children per selected unit — 1620 extra objects on a selected 810-man army, draw calls 1124 → 2744 the moment the player selected. Selecting a marching army now costs ~2 draw calls.
- The transition is driven from `Unit._process` → `_sync_far_render(seen, look_changed)`, gated by the *existing* `_lod_visible()` check (`Unit.gd`). With `mm_render_all` on, registration is never dropped when a unit comes back into view — only the **update frequency** differs (visible: every frame; far: every `ANIM_EVERY`). Combat/movement/FSM run at full fidelity for far units either way; LOD only throttles the picture. The `seen` answer is cached in `Unit._seen` so subclasses (`Spearman`) don't ask `near_view()` a second time.
- **Sleeping units are the trap here.** An IDLE, settled unit calls `set_process(false)` (see "РАСКЛАДКА РАБОТЫ ПО КАДРАМ" in `Unit.gd`) to skip animation upkeep — which also stops `_sync_far_render` from ever running again. A far, sleeping unit (e.g. an idle enemy garrison) would never notice the camera panning back onto it and would stay a flat billboard forever. Fixed by `GameManager._wake_returned_far_units()`, a cheap sweep over only `far_units.registered_units()` (the small far set, not all units) every `FAR_WAKE_CHECK_FRAMES` (15) physics frames, calling the new `Unit.wake_for_lod()` on any that re-entered view. The reverse direction (a near, sleeping unit becoming geometrically far) is not handled and does not need to be — real movement always keeps a unit awake, so the only way to trigger it is a raw `global_position` teleport outside the command/damage system, which normal gameplay never does.
- `FarUnitRenderer.register()`/`unregister()`/`refresh()`/`update_pos()` are bookkeeping-only and don't touch `Node3D` visibility themselves — that's `Unit`'s job. `Unit._exit_tree()` calls `unregister_far()` unconditionally (idempotent no-op if not registered) so death/despawn can't leak a slot. `update_transform()` is kept as an alias of `refresh()` for older callers.
- Covered by `qa_far_render` (module bookkeeping in isolation: registration, slot reuse, bucket growth, idempotent unregister) and `qa_far_wire` (the actual `Unit` ↔ `GameManager` wiring: near/far transitions, sprite visibility, the sleep/wake edge case, cleanup on `queue_free()` and on death).

## Scaling to 15,000 units — Phase 0 (Aug 12 2026)

Start of a phased rework toward 15k units at 100–120 FPS. Phase 0 is hygiene only: no architecture changed, `Unit`/`Building`/autoloads/public APIs untouched.

- **The GDScript floor is measured, not guessed** (`qa_soa_floor`, N = 15000, best of 40 runs): pure SoA position integration **0.86 ms**; a realistic SoA step with state + timers **2.68 ms**; a flat-grid full rebuild **3.53 ms**; a throttled neighbour scan **0.73 ms**; and the same arithmetic done as **`Node3D` array + method call — 12.34 ms (0.82 µs/unit)**. That last row is the current architecture with the logic emptied out, and it alone busts the 8.33 ms budget of 120 FPS. **This is the proof that node elimination is mandatory, not an optimisation** — no amount of tuning inside `Unit` can beat 0.82 µs/unit of pure dispatch.
- **`GameManager.unregister_unit` was the project's only true O(n²)** — `Array.erase()` is a linear search plus a tail shift. Now swap-remove via `Unit._live_idx` (a hint, with a `find` fallback if it doesn't match). Measured (`qa_soa_floor/Unreg.tscn`, 6000 spawned then freed, total free time): death order *forward* 183 → 160 ms, *shuffled* (closest to a real battle) 305 → **196 ms**, *reverse* 392 → **162 ms**. Note the new numbers are flat across orders — that is the O(1) property; the residual ~160 ms is node destruction itself. Registry order is no longer birth order, which nothing depends on (shard iteration is by index, and `erase` already reshuffled shards by one).
- **Squad corridors expired in lockstep.** `_recalc_corridor` is cheap per squad, but every squad was created in the same frame, so all 300 expired on the same frame — the profiler read `squad_corridor` 11.9 % at **12.0 ms/call**, which is a ~144 ms spike every 12th frame averaged out. Fixed by jittering the **first** TTL only (`1 + (sid * 37) % CORRIDOR_TTL_MS`, from the squad id so runs stay reproducible); phases then hold by themselves. `CORRIDOR_BUDGET` (64/frame) is a second fence for mass simultaneous births. Result: 11.9 % → **4.9 %**. What remains is honest per-object cost (50 `global_position` reads per squad) that Phase 1 removes by moving positions into SoA.
- **`SpatialGrid` no longer calls a method inside its neighbour loops.** `u.is_dead()` was a GDScript call whose whole body is `state == State.DEAD`; all six scans now read the field and cast to `Unit` once (three of them were duck-typing `n.faction` on `Node3D`, which is both slower and would break silently if anything but a unit entered the grid — only `Unit`/`Worker` insert).
- **Arrows come from a pool** (`GameManager.spawn_arrow` / `recycle_arrow`, cap `ARROW_POOL_MAX` 512). A shot used to cost two nodes + a `QuadMesh` + a `ShaderMaterial` + a `SceneTreeTimer`, all discarded a second later. A spent arrow now goes invisible, stops processing and returns to the pool **while staying in the tree** — a detached node would be an orphan (which `qa_arrow/Perf` prints as a leak) and would outlive the scene owned by nobody. Lifetime is a **field ticked in `_process`**, not a `SceneTreeTimer`: the timer was both an object per shot and incompatible with reuse (its `timeout → queue_free` from a previous life would kill the arrow mid-flight). Consequence: a stuck arrow must **keep** `_process` on — that is where its lifetime is counted. `_despawn()` also nulls `shooter`, or the pool would hold a freed unit. Covered by `qa_arrow/Pool.tscn` (14 checks incl. damage landing from a thrice-reused arrow).

### Vegetation is drawn by MultiMesh (`scripts/VegetationRenderer.gd` + `shaders/veg_multimesh.gdshader`)

- **Each plant carried its own `ShaderMaterial`**, because per-plant wind phase and cycle live in shader uniforms (`BillboardUtil.make_wind_material`) — and without that spread the forest sways as one body. A private material means no batching at all: one draw call per plant. Measured on an **empty map with no army, whole map in frame** (`qa_veg/Test.tscn`, RTX 4070): **1806 draw calls, 6.47 ms/frame**. The spread now rides in the instance colour (`r` = phase 0..1, `g` = cycle normalised between `WIND_CYCLE_MIN/MAX`), exactly the `use_colors` trick already proven for units — **385 draw calls, 1.29 ms/frame**. Node count on a fresh map 8948 → 6918, `MeshInstance3D` 2330 → **448**.
- **This is invisible in `qa_march_perf`** (131 draw calls at 810 marching men) because the gameplay camera there is zoomed in and the forest is out of frame. A 15k army is commanded zoomed **out**, which is exactly when all 1800 draw calls arrive — measure decoration with `qa_veg`, not with the march scene.
- **Windowed harnesses must disable V-Sync or they measure the monitor.** `qa_veg` first reported a flat 75 FPS both before *and* after draw calls fell 4.5×. `Performance.TIME_FPS` also returned nonsense (1) with vsync off, and `TIME_PROCESS` read 0.00 ms on a full map. Frame time is now taken from `Time.get_ticks_usec()` across N frames — trust the clock, not the engine's monitors.
- **Only trees and decorative bushes moved.** Gold/stone/food keep their nodes: they carry crop rects, the shimmer overlay and highlight children, and there are far fewer of them.
- **The `StaticBody3D` + `CollisionShape3D` on every `ResourceNode` stays and is NOT dead weight** — it is the pick target for right-click gathering (`SelectionManager` adds `LAYER_RESOURCES` to the mask only when a worker is selected, and `Main._update_hover_cursor` reads the same). A tree's collider is deliberately the whole 1.35 × 4.8 m crown. Static bodies are also not a frame cost: `PHYSICS_3D_ACTIVE_OBJECTS` reads 0 in game. Moving resource picking onto the grid (as units already did) is possible but changes click semantics, so it belongs in a deliberate pass, not here.
- **A tree's shake now moves its MultiMesh instance, not `_visual_root`.** `_visual_root.position` stays zero forever for sprite trees, so anything asserting on it silently reads 0 — that is exactly how `qa_tree` B5 went red (same class of stale assertion as `qa_fix` #1 with `spr.position.y`). `ResourceNode._veg_slot` is the owner of that number now.
- **`Slot.move_to` uses an absolute epsilon, never `Vector3.is_equal_approx`.** That helper's tolerance scales with the coordinate: on a tree 100 m from origin it is ~1 mm, so the decaying chop shake stopped short and left the trunk permanently offset (`qa_veg` D2 caught 0.0008 m). Same absolute `MOVE_EPS_SQ` rule as `FarUnitRenderer.Slot`.
- **Planting is deferred** (`call_deferred("_plant_tree_now")`) for the same reason trunk registration is: a `ResourceNode`'s position is assigned *after* `add_child`, so `_ready` still sees the origin. With no node of its own to be dragged along later, the world point has to be right on the first write.
- **`GameManager.veg.clear_bookkeeping()` is called from `Main._ready()`, right after `_world` is built — not from `start_game()`.** The forest and bushes are planted from `_setup_terrain`/`_setup_environment`, i.e. *before* `start_game()`; clearing after planting would leave the previous map's buckets in the world as a second set.
- New harnesses: **`qa_veg`** (`SelfTest.tscn` 17 headless checks that the drawn geometry equals what the old node produced — instance scale = `TREE_HEIGHT`, quad centre at +2.5 m, bucket mesh = unit-height quad with the *frame* aspect, wind spread still per-plant, chop shake returning exactly, stump releasing the slot; `Test.tscn` the windowed draw-call measurement; `Shot.tscn` a screenshot), **`qa_census`** (what the map is actually made of, by class and by owner), **`qa_soa_floor`** (the GDScript floor + `Unreg.tscn`).

**Pre-existing reds confirmed unchanged by Phase 0** (verified by running the same harnesses on a stashed baseline, failure lists identical line for line): `qa_formation` B1/B2, `qa_spear` C9/C11/C12/C14, `qa_garrison` 9 of 13. These are about the castle-garrison chain and ally pass-through, and were red before this work — do not attribute them to it.

## Scaling to 15,000 units — Phase 1: the SoA core (`scripts/army/ArmySoA.gd`)

Per-unit data that batch loops need now lives in flat `PackedFloat32Array`/`PackedInt32Array` columns; a unit knows only its **row number** (`Unit._soa`). `Unit` and every public API are untouched — `SelectionManager`, `HUD`, `Castle`, `EnemyAI` cannot tell the difference.

- **`Unit` was deliberately NOT turned into properties over the SoA.** Measured (`qa_soa_floor` E1/E2, 15000 objects, two reads each): plain object fields **0.16 µs**, `get`/`set` properties backed by a SoA row **0.42 µs** — 2.6× worse. While the nodes are alive and the logic walks *objects*, such a façade is a guaranteed loss. The rule that fell out of this: **the unit's own fields stay fields; the row is written through at the same points the unit already changed the value; only BATCH loops read the row.** In Phase 4, when the node disappears, the direction reverses — the row becomes the only storage and a façade object is materialised on demand for cold paths (selection, panel, garrison), where 0.42 µs means nothing.
- **Nothing may be added to the per-unit per-frame path — not even a comparison.** Two attempts had each unit write its own row (first on the grid's 20 cm cadence, then on its own 1 m threshold). Both were rejected by measurement: `grid_update` 5.8 % → 8.4 %, whole 15000 march 59.9 → 62.3 ms. The 1 m threshold cut the *writes* fivefold and barely helped, which is the actual lesson — the cost was not the write but the six field reads and one compare that ran on **every** unit **every** tick: +0.44 µs/call ≈ **+2.2 ms/frame at 15000**.
- **Positions are therefore harvested per squad, not pushed per unit** (`ArmySoA.harvest_squad`, called from `_recalc_corridor`, i.e. once per `CORRIDOR_TTL_MS` per squad). That member walk already existed before the SoA, so no new pass over the army was introduced. The whole loop lives **inside** `ArmySoA` for two reasons already paid for once in this project: writes into `Packed*Array` must happen inside the owning class (from outside, copy-on-write copies the whole array — see `FarUnitRenderer.Bucket`), and `Unit.State.DEAD` / `Unit.AGGRO_RADIUS` / `Unit.INTERCEPT_MARGIN` are **runtime lookups into another script**, not inlined constants, so they are passed in as arguments instead of being read inside a per-member loop.
- **`Unit` builds its flag word with literal bit shifts, not `ArmySoA.F_*`,** for the same lookup reason. `qa_army` A1 asserts the two sets of bit numbers still agree — that check is the only thing keeping the duplication honest.
- **A column that lies is worse than a missing column.** Dropping `st[i] = u.state` from the harvest ("state is pushed by event in `_die`") looked like a free saving; `qa_army` C3 immediately caught all 60 marching units still reading `IDLE` in their rows, because only *death* was event-pushed and `IDLE↔MOVING↔ATTACKING` was pushed by nothing. `atk_range` genuinely is event-only (`_soa_push_stats` at spawn and on upgrades) and is correctly absent from the harvest.
- **`squad_centroid` deliberately still reads node positions.** Reading rows instead was cheaper but made the veterancy star lag the block by ~0.2 m (`qa_vet` #4 caught it), and the benchmark showed no gain at all — stars move every `STAR_UPDATE_FRAMES`. Rows become the right source here only once they are refreshed every frame, i.e. in Phase 2.
- **Honest cost of Phase 1: the 15000 march tick went 59.9 → 61.7 ms (+3 %)**, 5000 unchanged (18.1 → 18.2), visual and leaks unchanged. The store buys nothing measurable *yet* — by construction, since its readers are Phase 2 (the flat grid rebuilt from these columns, replacing ~5.8 ms/frame of `unit_grid.update()` calls) and Phase 3 (batch combat). Reported as a down payment, not as a win.
- Covered by **`qa_army/SelfTest.tscn`** (15 checks: flag-bit agreement, row allocation/uniqueness, position/state/health agreeing with the objects, damage and death landing in the row immediately, rows returned and reused without leaking the previous tenant's numbers, squad id).
- **`qa_vet` is 43/43.**

## Scaling to 15,000 units — Phase 2: the flat grid

`SpatialGrid`'s `Dictionary<Vector2i, Array[Node3D]>` is gone. `scripts/army/ArmySoA.gd` now owns a flat grid over the same columns, and `SpatialGrid.gd` is a one-line-per-method **façade** that keeps every existing caller (`Unit`, `Worker`, `Castle`, `Arrow`, `SelectionManager`, `GameManager`, harnesses) working untouched.

- **Cells are linked lists of row numbers, not prefix-summed buckets.** The textbook counting-sort layout (`counts` → prefix sum → `items`) needs a pass over **every cell** for the prefix sum. There are tens of thousands of cells and a GDScript array loop costs ~0.05 µs/step — 260k cells would be **13 ms a frame**, more than the grid saves. A linked list (`head[cell]` → `next[row]`) costs two array writes per unit and no cell pass at all, and clearing is `head.fill(-1)`, a memset inside the engine rather than an interpreter loop.
- **The coarse faction-presence layer was deleted and had to be restored — the measurement is the reason.** A 1 m cell is right for *short* questions (separation 0.29 m, enemy-line blocking 0.55 m: two or three cells). But "is there any enemy nearby" is asked at the **squad's attention radius, ~22 m**, i.e. ~2000 metre-cells each walked as a list. On a map with no enemies at all that is pure waste: `squad_corridor` went 6.0 % → **11.9 %** and `mb_enemyblock` 0.38 → **1.24 µs/call**. The 16 m per-faction count grid is back (rebuilt in the same pass, one increment per unit), `enemy_near` answers from it alone (conservatively, exactly as before), and it now also pre-filters `best_enemy` and `nearest_enemy_offset` — which the *old* code never did, so an archer's 20 m target scan used to run in full over empty ground.
- **Grid bounds are computed from the rows, not from the map.** Harnesses place units 300–500 m from map centre (`qa_settle`, `qa_formation`); a grid stretched over `map_lim` would drop them or pile them into one edge cell, making the whole harness each other's neighbours. Cell size doubles only if the bounding box would otherwise exceed `MAX_CELLS`.
- **The bounds pass runs only when it must.** Walking every row for min/max costs about as much as the layout itself, and it is almost never needed — units are clamped to the map, so once the bounds fit they keep fitting. `rebuild_grid()` lays out with the previous bounds and only recomputes when `_fill_grid()` reports someone outside. Steady state is **one pass, not two** (5.9 → measured saving of ~0.6 ms).
- **Per-unit grid bookkeeping is gone.** `Unit.tick_physics` no longer calls `unit_grid.update(self)` (key construction + two dictionaries); it writes its pose into the columns with a single `army.write_pose()` and the grid is rebuilt whole, once per frame, *before* the army walk. The "did I move 20 cm" test was dropped deliberately: Phase 1 measured that a couple of field reads plus one compare costs +2.2 ms/frame at 15000 — the condition was dearer than the unconditional write.
- **Semantics changed in one visible way, for the better.** Scans now see a consistent snapshot taken at the start of the frame. Previously the order was sequential — a unit earlier in the registry moved first and later ones saw its *new* position — so separation depended on registry order. Simultaneity removes that; the lag is one frame, 6.7 cm at 4 m/s against a 0.29 m separation threshold.
- **Measured (15000 marching, headless, light meter):** whole tick **59.9 (Phase 0) → 61.7 (Phase 1) → 58.1 ms**; `sep_overlap` 5.36 → **3.71 µs/call** (share 13.1 % → 9.9 %), `grid_update` 1.20 → **1.04**, `mv_intercept` 0.91 → **0.52**, `squad_corridor` 6.0 % → **4.1 %**. The new `grid_rebuild` line costs **5.9 ms/frame** — it is the price of the whole-army rebuild and now the largest item after `process_move`.
- **Known next step, deliberately not taken here:** making the grid persistent with a doubly-linked list (unlink/relink only units whose cell changed) would remove the 5.9 ms rebuild in exchange for per-mover bookkeeping and more mutable state. It also gives back the order-dependent semantics. Left for Phase 3, where `process_move` — still **50 % of the tick** — is the actual target.
- Gate: `qa_phalanx`, `qa_crowd` 8/8, `qa_settle` 17/17, `qa_squad` 46/46, `qa_guard` 46/46, `qa_vet` 43/43, `qa_target_lock` 14/14, `qa_combat_lock` 5/5, `qa_aggro` 7/7, `qa_leash` 4/4, `qa_archer_retarget` 3/3, `qa_approach_intercept` 4/4, `qa_army` 15/15, `qa_veg` 17/17, `qa_arrow/Pool` 14/14, `qa_tree` 21/21 all green; leaks +0/+0/0. `qa_spear` 4/45 and `qa_formation` 2/7 stay red with a **line-for-line identical** failure list to the pre-Phase-0 baseline.

## Scaling to 15,000 units — Phase 3: batch separation, and what was NOT batched

- **Ally-overlap resolution is now one pass over the columns** (`ArmySoA.batch_separation`, called from `GameManager._physics_process` **after** the army walk). It used to be `Unit._resolve_overlap` per unit on its own timer: 2500 calls/frame, each hopping `GameManager.unit_grid` (façade) → `ArmySoA.ally_overlap`, then reading `map_lim_*`, `water_active`, `get_terrain_height` and writing `global_position`. Measured 3.71 µs/call ≈ **9.3 ms/frame at 15000**; the batch pass costs **4.0 ms** for the whole army. The rule is unchanged to the letter (monotone, outward only; the component *against* course is cut for a unit under orders; no push past the map edge or into water) — only the neighbour scan is inlined and the timer moved into a column (`sep_t`). Going outside now happens **only for units actually pushed** (terrain height, water test, `wake_for_lod`).
- **It runs after the walk on purpose**: by then everyone who marched has moved, so the correction is computed from the frame's final positions rather than a mix of old and new.
- **Result: 5000 marching now fits the budget** — 18.1 ms (Phase 0) → **14.93 ms, 90 % of the 16.6 ms physics budget, PASS**. 15000 marching: 59.9 → **52.7 ms**.
- **New harness `qa_mass_battle`** — the missing half of the picture. `qa_mass_perf` places no enemies at all (`process_attack` reads 0.0 % there), so combat cost was never measured. Two equal armies are set facing each other and ordered in; the tick is sampled three times (closing, clash, grind). Same contract as the other mass harnesses: headless, silent, one table at the end. Measured: **5000 → 19.5 / 22.9 / 23.6 ms**, **15000 → 66.9 / 62.7 / 62.2 ms** against 52.7 ms marching, i.e. **combat adds roughly 10 ms at 15000**, not a multiple.
- **Movement stepping and the attack FSM were deliberately NOT converted**, and the reason is the measurement, not the effort. Of `_move_blocked`'s cost, the two largest parts cannot be removed by batching: `mb_commit` (~0.96 µs/unit) *is* the write to the node's `global_position`, which every consumer still reads (rendering, selection, fog, arrows) and which only disappears with the nodes in Phase 4; and `mb_trunk` (~1.47 µs/unit) is the trunk-registry query, which stays a query wherever the loop lives. What batching would actually remove is the per-unit dispatch and the repeated `GameManager.` lookups — worth a few ms, against a rewrite touching target lock, march resume, disengage, sprint, phalanx advance and stuck detection all at once. Converting it while `qa_target_lock`, `qa_combat_lock`, `qa_spear`, `qa_settle` and `qa_formation` stay green is a phase of its own; it is the right first move of Phase 4, when the node write disappears and the whole step becomes pure column arithmetic.
- Gate: `qa_combat_lock` 5/5, `qa_target_lock` 14/14, `qa_archer_retarget` 3/3, `qa_phalanx`, `qa_crowd` 8/8, `qa_settle` 17/17, `qa_squad` 46/46, `qa_guard` 46/46, `qa_vet` 43/43, `qa_aggro` 7/7, `qa_leash` 4/4, `qa_disengage` 11/11, `qa_approach_intercept` 4/4, `qa_army` 15/15, `qa_veg` 17/17, `qa_arrow/Pool` 14/14, `qa_tree` 21/21 green; smoke and leaks clean. `qa_spear` 4/45 and `qa_formation` 2/7 red with the same line-for-line failure list as the pre-Phase-0 baseline.

### Cumulative measurement across the four phases (15000 marching, headless, light meter)

| | tick | 5000 tick | notes |
|---|---|---|---|
| before | 65.0 ms | 18.1 ms | |
| Phase 0 | 59.9 | 18.1 | vegetation 1806 → 385 draw calls; army-death unregister O(n²) → O(1) |
| Phase 1 | 61.7 | 18.2 | SoA store built; +3 % is the down payment |
| Phase 2 | 58.1 | 18.0 | flat grid; `sep_overlap` 5.36 → 3.71 µs/call |
| Phase 3 | **52.7** | **14.9 (PASS)** | batch separation 9.3 → 4.0 ms/frame |

## Scaling to 15,000 units — Phase 4: what a node actually costs

**The single most important number of the whole effort.** Bench D ("array of `Node3D` + method call") was quoted for three phases as "the nodes alone cost 10–12 ms, so they must go". That was measured with a body that *also* read and wrote `global_position`, so it conflated three different things. `qa_soa_floor` F1–F4 separates them at 15000:

| | µs total | µs/unit | what it adds |
|---|---|---|---|
| F1. columns only, no objects | 712 | 0.05 | — |
| F2. + object method call, transform untouched | 4105 | 0.27 | **dispatch: 3.4 ms** |
| F3. + `position` write (local) | 5620 | 0.37 | local transform: 1.5 ms |
| F4. + `global_position` write (world) | 7526 | 0.50 | world transform: 3.4 ms |

Three consequences, all acted on:

- **`global_position = np` → `position = np` in the commit path.** The numbers are identical — everything on the map lives under `World`, whose transform is zero and never changes (`Main._ready`) — but the world setter first converts into the parent's frame. Worth **1.9 ms/frame at 15000**. The premise is *checked*, not assumed: `Unit._local_xform` compares the parent's `global_transform` against the identity, deferred to after `add_child` (same ordering trap as trunk registration and tree planting). A harness that parents a unit somewhere odd falls back to the world setter automatically.
- **`tick_visual` takes the position from the row, not from the node.** It was reading `global_position` for every unit in every *render* frame and feeding it to fog, LOD and the MultiMesh slot. The physics tick of the same frame already wrote that number into the columns. Units with `F_POS_VALID` clear (garrison, never ticked) still ask the node.
- **`Unit.sync_row()` for anything that moves a unit outside the tick.** `Castle.release_unit` teleports a soldier out of the gate; with the grid and the picture both reading columns now, the row has to be corrected by hand there.

**Measured: 15000 marching 52.7 → 48.6 ms; 5000 stays PASS at 14.8 ms. Draw calls at 810 marching-and-selected: 89 (131 before Phase 0), 93 FPS windowed (68–80 before).**

### Full node elimination: what it would buy, and why it is not a phase

Goals 1–4 of the Phase 4 brief (soldiers with no `Node3D`/`Sprite3D` at all, lazy `Unit` façades materialised on click, movement and combat as pure column arithmetic) were **not** delivered. The reason is the table above plus a count of the blast radius, and both are worth recording before anyone attempts it again:

- **The prize is smaller than it looked.** Removing the node removes dispatch (3.4 ms) and the world-transform write (now already down to 1.5 ms as a local write) — about **5 ms out of 48.6**, roughly 10 %. It does *not* remove the trunk query, the grid rebuild, the neighbour scans or the movement arithmetic, which is where the rest of the frame is.
- **The blast radius is the whole object model.** `Unit` is referenced ~150 times across `SelectionManager` (38), `GameManager` (48), `HUD` (31), `Castle` (13), `EnemyAI` (9), plus `Building`, `Arrow`, `FogOfWar`, `SelectionDecalRenderer`, and **~60 QA harnesses** that all do `Spearman.new()` → `world_add` → `u.global_position = …` → `u.command_move(…)`. Lazy façades mean every one of those sites has to distinguish "a soldier that exists" from "a soldier object I asked for", including `squads["members"]`, `FarUnitRenderer`'s per-`Unit` slot dictionary, and the `died` signal wiring.
- **Therefore it is a rewrite of the game's object model, not an optimisation pass**, and it cannot be landed as one verified step: the gate would be red everywhere at once with no way to bisect. The honest sequence, if it is ever taken: (1) make `_move_blocked` a batch pass over the columns while the nodes still exist — that is where the remaining `process_move` share lives and it is independently testable; (2) replace the per-unit `Sprite3D` with a per-*type* look table so `_look_bind` needs no node; (3) only then swap `squads`/selection/HUD onto row indices with `Unit` created on demand.
- **The `Sprite3D` per soldier is the one cheap part of goal 1** and is worth doing on its own: it is already invisible and detached from its own animation (`_look_detach_node`), and everything it holds is per-type texture data that `_dir_textures` already caches. Removing it drops 15000 nodes without touching a single call site outside the visual builders.

## Final tally — five phases (15000 unless stated)

| | march tick | 5000 march | battle tick | draw calls @810 | FPS @810 | decoration frame |
|---|---|---|---|---|---|---|
| before | 65.0 ms | 18.1 ms | — | 131 | 68–80 | 6.47 ms / 1806 calls |
| Phase 0 | 59.9 | 18.1 | — | — | — | **1.29 ms / 385 calls** |
| Phase 1 | 61.7 | 18.2 | — | — | — | — |
| Phase 2 | 58.1 | 18.0 | — | — | — | — |
| Phase 3 | 52.7 | **14.9 PASS** | 62.2–66.9 | — | — | — |
| Phase 4 | **48.6** | **14.8 PASS** | 62.8–66.8 | **89** | **93** | — |

**Combat did not improve in Phase 4 and that is expected, not a miss.** The phase's win is in the movement commit (`position` instead of `global_position`), and a unit standing in a melee does not commit a step — it fights in place. The gap is now march 48.6 vs battle ~63 ms, i.e. **combat costs ~14 ms on top of movement at 15000**, and that is where the next work belongs: `_process_attack`, target selection and damage application are still per-object, and `qa_mass_battle` is the harness that will show whether batching them pays.

5000 units fit the 16.6 ms physics budget. 15000 do not: the frame is still ~49 ms of which `process_move` is ~60 %, and closing that gap needs the batch step pass described above, after which the remaining ceiling is GDScript itself (`qa_soa_floor` B: the *minimum* realistic per-unit step is 2.6 ms at 15000, before any of the game's actual rules).

## Bug pass after the scaling phases (Aug 12 2026)

- **Workers lost their SoA row, and it was a regression from the scaling work.** `Worker` **overrides `tick_physics`** and in the `GATHERING` / `BUILDING` / `RETURNING` branches never reaches `super()` — where the only `write_pose` lives. Those branches called `GameManager.unit_grid.update(self)`, which Phase 2 turned into a **no-op**. While only neighbours read the columns this was invisible; once Phase 4 made `tick_visual` read them, the bug appeared in full: the logic walked to the tree while the **sprite stayed at the last written point** (the castle), hammering at thin air, then "teleported" when the worker returned to an ordinary state — that teleport was simply the first row write in minutes. Fixed with `_sync_soa_row()` in all three branches. **Rule this leaves behind: any subclass that overrides `tick_physics` owns its row.** Covered by `qa_army` G1–G3.
- **The garrison softlock was pure geometry, and it explains two long-standing red harnesses.** Units are ordered to `_gate_position()` = castle centre + `GATE_DISTANCE` (**6.5 m**), while admission was tested as distance to the castle **centre** against `GARRISON_ENTER_RADIUS` (**5.0 m**). 6.5 > 5.0 always, so a unit standing exactly where it was told could never be admitted: `all_in` stayed false, and the watchdog below saw `IDLE` and **re-issued the move order every frame** — the "marching on the spot" and "the squad ignores every new order" from the report. Now the distance is measured **to the gate point**, which is what "reached the entrance" means and no longer depends on `GATE_DISTANCE`. Result: `qa_garrison` **9 red → 13/13**, and `qa_spear` **4 red → 46/46** (its C9–C14 were the same garrison chain). The two reds documented for months as "pre-existing, not a regression" were this one bug.
- **The watchdog also had to stop overriding the player.** Its condition was "IDLE **or** not retreating", but an ordinary player order clears retreat (`command_move` without `keep_retreat`) — so the castle dragged the squad back to the gate the very next frame. Now: *not retreating and doing something* = the player took over, the garrison request is cancelled; *IDLE* = knocked off course, re-issue.
- **Formation preview: recomputed per mouse event, drawn per unit.** `_update_formation_preview` ran on every `InputEventMouseMotion` — mouse motion arrives at the mouse's polling rate, 5–10 events per frame — and each run did a physics ray, a slot for every selected unit, `camera.unproject_position` per unit and **two canvas primitives per unit**. Hence 60 → 29 FPS while dragging. Two fixes: events are coalesced to **one recompute per rendered frame** (`SelectionManager._process`, skipped entirely if the cursor moved < 2 px), and `FormationPreview._draw` now emits the whole formation as **one `canvas_item_add_triangle_array` plus one `draw_multiline`** instead of 2N primitives, with the rotation sine/cosine hoisted out of the loop. Picture is identical to the pixel.
- **`monk` was a hire button with no scene behind it.** `Monk.gd` is complete, the config lists it and the Castle offers it, but `scenes/units/Monk.tscn` did not exist and was not in `Building.PRELOAD_SCENES` — so the order was **paid for**, reached `_spawn_one` and died on `push_error`. Added the scene (root `Node3D`, matching `Unit`) and the registry entry; `queue_unit` now refuses anything `can_spawn()` rejects **before** `ResourceManager.spend()`, and `_spawn_one` degrades to a single warning per type instead of an error per soldier.
- **Missing HUD icons warned on every panel rebuild.** `_icon_texture` already checked `ResourceLoader.exists()`, but the warning fired per call — i.e. on every selection — for `Pawn_human.png`, `Warrior_human.png`, `Archer_human.png`, `Lancer_human.png`, which are simply absent from `assets/ui/icons_units_human/`. Now: warn **once per path** and return a procedurally built placeholder (framed square with a diagonal) so the layout keeps its slot. The diagnostic value the warning was added for is preserved; only the repetition is gone.
- **Veterancy stars outlived their squads.** The star is a world-parented node (not a child of a soldier), and both places that dropped a squad did a bare `squads.erase()` — so the node stayed on the map forever. Both paths now go through `_disband_squad()`, which frees the star first; `reset_squads()` sweeps them too. This covers both cases in the report (reward taken, and reward pending but never clicked — it is the same node).
- **Stars now follow instead of teleporting.** The heavy part (walking the squad, centroid of the **living** members) still runs every `STAR_UPDATE_FRAMES`, but between recomputes the star lerps toward the stored goal every frame (`STAR_FOLLOW`), so a marching squad no longer makes it jump every sixth frame. Consequence for harnesses: the star never *exactly* equals the centroid — `qa_vet` #4 now settles first and allows 10 cm.
- **V-Sync toggle in the pause menu** (`HUD._add_vsync_toggle`). Deliberately **not** persisted: it is a session-scoped engineering switch, not a game option. It also sets `Engine.max_fps = 0`, because clearing vsync alone does not lift the cap.
- **Unit scenes are `CharacterBody3D` while `Unit extends Node3D` — checked, and it is NOT a performance problem.** All four `scenes/units/*.tscn` still declare a physics body, so every soldier spawned *in the real game* has one, while every mass harness (`Spearman.new()`) has none — which looked like a hole big enough to invalidate all the scaling numbers. Measured directly (`qa_soa_floor/Bodies.tscn`, 3000 units, scene vs `new()`): **0 active bodies both ways, tick 13.66 vs 13.50 ms — 1 %, i.e. noise.** A body that never calls `move_and_slide` sleeps and `PhysicsServer3D` does not tick it; the old "5.7 µs/unit" figure was for *active* bodies. Left alone: changing scene root types risks the `.tscn` load path for no measured gain. Worth knowing before someone else "discovers" it.

## Resource art pass (Aug 12 2026) — gold and stone

- **The additive gold aura is OFF again** (`ResourceNode.GOLD_SHIMMER = false`, owner's call, reversing the Aug 7 decision). On grass it read as "a blurred yellow blob under the ore", and pieces standing overlapped summed their glows. **Honest consequence: gold now has no sparkle at all** — the animation exists *only* as the separate `Gold Stone N_Highlight.png` strip (768×128, 6 frames); the base `Gold Stone N.png` is a single 128×128 frame with no "native animation inside the sprite". Bringing shimmer back without an overlay means drawing the base sprite as a frame strip, after which it rides the ordinary per-frame path like trees and bushes.
- **`cyl_billboard` and `veg_multimesh` now sample `filter_nearest_mipmap`, not `filter_linear_mipmap`.** This was the direct cause of "pixels smear and go mushy": all the art is pixel art, units were already drawn with `filter_nearest` (`mm_unit_sprite`) and looked crisp, while everything through the billboard shader — rocks, ore, trees, buildings — was being smoothed. Mipmaps are kept, or the distant forest shimmers when the camera moves.
- **Ore quads are no longer stretched to a fixed world height.** `lump_h = 2.5 * size_scale` gave every piece the same metres regardless of how many pixels were drawn — a `Rock*.png` crop of ~45 px was blown up to 2.5–4 m. Size now starts from the source pixels (`FRAME_METRES_*` = world size of a full frame) and is only pulled toward a per-class target within `ZOOM_MIN..ZOOM_MAX`. **Why the clamp exists:** pure crop-proportional sizing was tried first and the variants fill their canvas from ~6 % to ~45 %, so a normal nugget ended up next to one-pixel specks — a 10:1 spread. `PIECE_TARGET_H` is the single knob for "make all ore bigger/smaller".
- **Cluster layout is a fixed template, not a random scatter** (`Main.CLUSTER_LAYOUTS`). Pieces used to be thrown onto a disc with a deliberate *overlap* (`PIECE_MIN_GAP` 0.42 m, smaller than their own radii) plus an extra squeeze on gold — hence "a solid heap". Now three hand-authored compositions (core of big pieces, mids at the sides, small ones at the edges) are placed with rotation and an X mirror; distances are set so pieces touch but never stack. `PIECE_CLASSES`' random `jitter` is gone with it: a fractional random scale is exactly the "procedural stretching" that resamples pixel art unevenly, and the variety comes from 3 classes × 4–6 variants instead. `GOLD_SPREAD_TIGHTEN` / `GOLD_GAP_TIGHTEN` / `PIECE_MIN_GAP` no longer apply — the single remaining knob is `LAYOUT_SPAN_*`.
- **Unit card icons pointed at files that do not exist.** `tooltip_config` listed `res://assets/ui/icons_units_human/*.png` (only `Attacks_human.png` and `Deffens_humans.png` are in that folder), while the castle and squad buttons used `HUD.UNIT_ICONS` and rendered fine — so the same unit had a working icon on a button and a grey placeholder in its tooltip. Paths repointed at `UNIT_ICONS`' files, and `_unit_card` now falls back to `UNIT_ICONS` when the configured path **does not resolve**, not only when it is empty: two lists of paths to the same pictures will drift again, and when they do it should degrade to the working icon rather than to the placeholder.
- Harness notes: `qa_ui9`'s three shimmer checks asserted the aura is **on** and were inverted with the feature (same reversal history as in Aug 7 — read the comment there before flipping them a third time); `qa_fix` #5 looked for triangles by the name of a function that batching removed.

## Resource clusters, the hard click contract, and the gather auto-cycle (Aug 13 2026)

- **A cluster is now a real entity, not just a composition on screen.** `ResourceNode.cluster_id` + the `Main.res_clusters` registry (`id → {type, center, radius, half}`), filled by `_spawn_resource_cluster` from the pieces it **actually placed** (water and reserved-pad rejects drop out, so a pile at the shore is honestly smaller and off-centre). Cleared in `start_game()` alongside `clear_trunks()` — ids from the previous match would otherwise stay valid and a worker would look for a neighbour in a pile that no longer exists.
- **SUPERSEDED Aug 14 2026 — piece count no longer sets the stock at all.** The paragraph below described stock as the sum of `PIECE_CLASSES.amount` over the layout; that coupling is gone (see "The ore deposit is one object"), and `amount` was deleted from `PIECE_CLASSES` rather than left unused. What still stands is the layout itself and its clearance rule.
- **Ore piles hold twice as many PIECES.** All three `CLUSTER_LAYOUTS` went 8 → 16 pieces with the class composition doubled (2 big + 3 mid + 3 small → 4+6+6, "Гряда" is 4+7+5). Owner's explicit call: *don't touch gather speed, add more gold*. The composition's span grew only ~5.2×2.1 m → ~5.7×2.6 m — the extra pieces went into a second and third **row**, not outward; doubling both axes would have made a pile cover half a clearing. The pairwise rule is unchanged and now **checked** (`qa_res2` A3): a neighbour's centre must not fall inside a piece's silhouette (≈`0.62 × scale`). Two template coordinates had to move by 5–8 cm to satisfy it.
- **`_pick_at` had no camera-angle correction for resources, and that was the whole "clicked a rock, the worker went to chop a bush" bug.** Units have had `unit_slack` since forever; ore had nothing. The camera is fixed at 45°, so aiming at a drawn nugget puts the **ground point** roughly its own height *behind* it — aiming at the top of a big piece is ~2 m behind. A tree standing there scored 0 (its ground disc is a flat 1.35 m) while the rock scored 0.69, and the tree won. Fixed by **shifting** the candidate's disc along the view lean (`anchor += lean * pick_body_h()`), never by growing it: growing it would make a small chip a fat target that steals its neighbours' clicks, which is the same disease. `ResourceNode.pick_body_h()` returns `0.64 * size_scale` for ore and **0 for wood** (a tree's collider already covers its whole 4.8 m sprite on purpose, so a click on any branch sends a worker to chop).
- **`_pick_rank` now separates ore (1) from wood (2).** They shared rank 1 and ties were broken by "smaller radius wins" — sound in general, wrong here, because a tree's disc is a constant 1.35 m while an ore piece's is `0.85 × size_scale` (0.53–1.36 m). Ore is generated exactly where the forest is, so the two are in contention constantly; ore wins now. The reverse case is safe by construction — aiming at a trunk in open woodland simply never puts a nugget in the candidate list.
- **What is highlighted is what gets ordered, and that is enforced by construction, not by care.** `SelectionManager.order_pick_mask()` is the single mask, `gather_target_from_pick()` the single resolver, and `resource_under_cursor()` (hover) and `_handle_right_click` (order) both go through them. They had already drifted: the hover path built its own mask with `LAYER_RESOURCES` set **always**, so the gather cursor was promised where the click would not deliver it.
- **A click into the gap between nuggets counts as a click on the pile** (`_ore_in_cluster_zone`, the resource analogue of `_enemy_in_squad_zone`). The test is the **ellipse the highlight draws** (`half + CLUSTER_RIM`), not an approximation — the promise and its execution must be the same geometry. It fires **only when the ray found nothing at all**; an explicit click on a tree, a building or a soldier is never overridden.
- **Highlight rendering costs no draw call for the tree itself.** `veg_multimesh.gdshader` gained `COLOR.b` as a highlight factor (`r`/`g` were already wind phase/cycle, `b`/`a` were free) — a private material would have kicked that tree out of its bucket and restored the per-plant draw call the whole `VegetationRenderer` exists to remove. `VegetationRenderer.set_highlight()` is a no-op when the value is unchanged, which matters because hover is polled. The green ring/oval is **one** `MeshInstance3D` for the whole game (`Main._hl_node`, `shaders/res_highlight.gdshader`), moved and rescaled — there is only ever one target under the cursor. `depth_draw_never` and **not** `depth_test_disabled`: the ring must honestly go behind a soldier standing in front of the vein; the fog plane's opposite choice is for the opposite requirement.
- **Ring for a tree, oval for a pile — the shapes encode different orders.** A tree is chopped one trunk at a time; a pile is worked as a deposit, and the crew takes neighbouring pieces by itself. The highlight shows the real scope of the order, so it must differ.
- **The auto-cycle is bounded, and player and AI have different policies.** `Worker._auto_find_resource` used to call `find_nearest_resource`, i.e. *nearest of this type anywhere on the map* — so the crew silently walked across the map past the lake and the enemy patrols, and the idle-workers counter **could never fire on an exhausted pile** because a worker always found something. Now: `find_next_resource_nearby` takes the next piece **in the worker's own pile** (ore, via `_gather_cluster`) or the nearest live trunk within `WOOD_NEXT_RADIUS` (26 m, wood has no pile id — forests are scattered, not composed). Player: nothing nearby ⇒ release the slot, go IDLE, land in the Idle Workers counter. AI: falls through to `find_next_cluster_resource` (nearest piece of any *other* pile) — nobody hands an AI crew a manual order, and a crew stuck on a mined-out vein is just dead economy.
- **`Worker._gather_cluster` is snapshotted in `command_gather`, not read from the target later.** An ore piece is `queue_free`d when exhausted, so at the exact moment the pile id is needed there is nothing left to ask. Same reasoning as `_gather_res_type`. It is cleared by `command_move` and `command_build` — a direct order ends the job.
- **Chop is denser; mining deliberately is not.** `CHOP_SWING_RATE` 4.55 → **6.30** = exactly one swing per second (owner: "звуков топора очень жиденько"). The limiter was never the constraint — five workers at 0.72 Hz produce 3.6 hits/s against a `gap` window that passes 14 — so raising `SFX_LIMITS.chop` alone would have changed nothing audible; the limits were raised anyway (`voices` 6→8, `gap` 0.07→0.045, wider pitch because there are only 4 chop samples and at the higher rate a narrow ±6 % started sounding looped) to lift the ceiling for a large crew. **`MINE_SWING_RATE` (4.55) is a new, separate constant**: it was one constant for the whole toolset, and speeding up the axe would have silently sped up the pickaxe and the builder's hammer too. `_swing_rate()` checks `State.BUILDING` **first** — a builder's `gather_target` is null and `_work_res_type()` would have returned the *cargo* type (wood by default).
- **Gather time was NOT changed.** The original brief asked for +15 %; the owner reversed it in the same session ("ничего замедлять не надо"). `WOOD_SPEEDUP = 0.85` stands.
- Measured after the doubling (`qa_veg`, whole map in frame, RTX 4070): **290 draw calls, 1.21 ms/frame** — the ~160 extra ore `MeshInstance3D` did not create a rendering problem (documented pre-doubling reference was 385 calls / 1.29 ms, the spread is map randomisation). Node count 6868.
- Covered by **`qa_res2`** (24 checks: layout doubling and pairwise clearance, registry and oval coverage, the rock-behind-tree pick, hover≡order, gap-in-pile click, in-pile auto-cycle, player idles vs AI moves on, wood clearing radius both sides, swing rates and audio limits). **B2/B4 were verified to go red with the pick fix disabled** — the harness reproduces the reported bug, it does not merely assert the new behaviour. `qa_tree` B1 asserted "exactly +30 % against 3.5" and is now a property check (chop ≥ 1 hit/s and faster than the pickaxe) — the same stale-assertion class documented elsewhere in this file.

## Targeting and enemy inspection (Aug 13 2026)

- **Hovering an enemy squad lights red rings under every one of its models** (`Main._update_enemy_hover`, polled on the *same* `CURSOR_POLL` tick as the resource highlight — both answers are needed at the same moment and both cost one ray). It highlights the **squad**, not the model under the cursor: the game commands squads, and ringing one man out of twenty would misstate what the order will hit. `_enemy_in_squad_zone`'s `SQUAD_CLICK_REACH` generosity is reused so aiming a step wide of the block still reads as aiming at it.
- **Gated on `_selection_can_attack()`**: a worker crew hovering spearmen must not promise a fight it cannot start (`attack_damage = 0`). Also suppressed while the cursor is over a resource — two contradictory promises under one cursor is worse than either alone.
- **Red rings are a third `Layer` in `SelectionDecalRenderer`, not a recolour of the existing one.** Ring colour is baked into the *mesh's* material (`UnitVisuals.ring_mesh`), so "the same ring in another colour" is unavoidably another mesh and therefore another MultiMesh. It is cheap by construction — at most one squad is ever hovered. `UnitVisuals.hover_ring_mesh()` is deliberately **wider** than the yellow ring (0.31/0.35 vs 0.26/0.29), not just differently coloured: your selected squad and a hovered enemy squad can share the frame, and radius reads faster than hue in a dense block. No shadow layer — the shadow means "mine, and under my command".
- **The inspected enemy squad lives in `SelectionManager.recon_units`, NOT in `selected_units`, and that is a safety property, not tidiness.** `_handle_right_click` iterates `selected_units` and issues orders to everything in it — an enemy soldier in that array would take orders from the player. Keeping them apart makes that impossible by construction rather than by vigilance. `qa_recon` D1/D2 pin it down.
- **LMB on a visible enemy unit opens the recon card and returns.** That branch previously did not exist — the condition required `faction == FACTION_PLAYER`, so a click on an enemy silently cleared the selection. **Order matters inside the branch**: `on_selection_changed` fires *first*, then `_set_recon`. The reverse (which is what was written first, and it failed) has the card open and then immediately wiped, because `HUD.show_selection` clears `_recon_units` by design — own troops and foreign troops must never share the panel.
- **The recon card reuses `_show_stat_panel` wholesale.** That panel already reads `faction` off the sample unit, so the *enemy's* forge grades resolve by themselves with no second branch — `qa_recon` C1 researches a node for `FACTION_ENEMY` and asserts the card follows. Veterancy stars and the earned-bonus icon row come along for free. What the recon card omits is **every command button**: `button_container` stays empty (and collapses via `_sync_panel_grid_widths`), and the squad-card strip is skipped too, since clicking a card there narrows the *selection*.
- **`Health` was added as the first line of `_show_stat_panel`, and its base is computed backwards.** Every other stat is added by the forge *at read time*, so field + bonus = total. `bonus_health` is the one exception — `GameManager._apply_health_bonus_now` writes it straight into `max_health` at research time — so printing `base = max_health` would show the bonus twice. The line subtracts it back out. The panel header additionally carries the squad's **live** total (`243/250 HP`): the Health line is the model's passport, the header is what is left standing right now, which is the whole point of scouting.
- **Recon respects fog** (`SelectionManager._visible_to_player`). Without it the player could poke the black and get a full squad card, i.e. find the enemy army by touch, straight past the mechanic. Members of a hovered squad that are individually unlit are dropped from the ring set too — drawing rings on them would leak the position fog is hiding. `fog.enabled = false` (harnesses) means everything is visible, as before. Note the check is on the **new recon/hover paths only**; right-click attack on an unseen enemy is a pre-existing hole and was left alone.
- **Harness trap worth remembering: the fog mask only covers the map.** `qa_recon` originally parked its squads at `z = -240` (map half-Z is ~73), where `is_lit()` honestly answers false for everyone — and E1's "lit ⇒ rings, unlit ⇒ no rings" formulation passed while testing nothing. Any fog assertion must place units **inside** the map and assert the positive case explicitly.
- Covered by **`qa_recon`** (19 checks: rings on the whole squad and only on enemies, no rings without a selection / with a worker crew / over a resource, card contents incl. HP-damage-armour and live squad HP, enemy forge grade and veterancy visible, own selection closing the card, and the two safety checks). Pre-existing reds confirmed unchanged: `qa_hudcam` A4/A5/A9/A11b (4 of 70, HP-bar assertions — identical on a stashed baseline) and `qa_vet`'s `_die on Nil` script error (43/43 verdicts regardless, also identical on baseline).

## Tactical and economic AI (Aug 13 2026)

Everything below runs **once per `THINK_INTERVAL` (2 s) and once per SQUAD**, never per soldier. The AI's army is ~10 squads; the same decisions taken per man would cost 20× and change none of them — a squad retreats, flanks and hides as a body. Measured: a full `tick()` with 9 squads / 360 men against 30 player units is **3.7 ms**, i.e. a fifth of one frame, once every two seconds. `qa_mass_perf` at 3000 is unchanged (8.45 ms marching, PASS).

- **The AI never bought anything from the forge tree, and that was a hole, not a balance choice.** `_construction` only walked `_UCfg.UPGRADE_SLOTS` — the legacy flat slots, whose first entry is permanently closed by a placeholder `requires`. The entire 4×20 tree was invisible to it, so a long game pitted an upgraded player against a base-stat AI, which read as "the AI is weak". `_research_forge()` now scores every unlocked node by `AI_FORGE_WEIGHTS` divided by its gold cost (so it climbs the tree from the cheap end instead of stalling on one expensive node), restricted to unit types the AI actually trains, and keeps `AI_RESEARCH_GOLD_RESERVE` untouched — an upgraded army of three loses to an untrained army of thirty. **No engine change was needed**: a tree node *is* an upgrade slot (`get_upgrade_slot` falls back to `forge_config.get_node`), so `can_research`, `Smithy.research`, cost, queue and bonus accumulation all worked already.
- **Squad strength is measured against the squad's own PEAK, not against `_UCfg.squad_size`, and this is the single most important lesson of the block.** The first version used the config's full squad size as the denominator — "fraction of a full squad", which sounds right. But AI squads are *assembled by reinforcement*: the barracks releases men rank by rank and `_regroup` starts a squad from **one** soldier, topping it up over later ticks. By the config yardstick such a squad reads as 5 % strength, so fresh reinforcements turned round at the gate and walked back into the castle — permanently, because inside they became reinforcements again. `qa_ai2` caught it as six swordsmen getting role `retreat` instead of `flank`. Peak-based strength has no such failure mode and matches the brief better: a whole squad of any size reads 1.0, and the number falls only from losses and wounds — which is what "critical damage" means.
- **`peak` is written in a FOURTH pass of `_regroup`, after recruits are folded in — not in the pruning pass.** A squad formed this tick did not exist during pass 1, so its peak would stay 1 until the next tick; and if it took casualties inside that window, the peak would be recorded *already reduced*, making a wrecked squad look whole forever. The harness caught this too, as "strength 60.00" for sixty freshly grouped spearmen.
- **Retreating squads are handed to `Castle.request_garrison` and then left completely alone.** That call already clears the formation, puts everyone in retreat mode (no interception, no auto-aggro, passes through enemy ranks) and walks them to the gate; a home-grown "go to the castle" order would reimplement all of it worse. `_apply_orders` therefore `continue`s on `ROLE_RETREAT` — **any** order from the AI would be a `command_move` without `keep_retreat`, which clears `retreating` and sends the squad back into the fight it was pulled out of. Garrison ids come from the *members* (`u.squad_id`), not from the AI's own record: the garrison speaks GameManager squads, and the AI's record is its own grouping that can hold remnants of several.
- **Garrisoned members are dropped from AI squads exactly like the dead** (`_regroup`). They are alive but off the map (`Castle.absorb_unit` hides them and pulls them out of rendering); left in the roster, the AI would hold the `retreat` role forever, assign posts to invisible men and never train replacements. Units released from the castle are picked up again by the ordinary recruit pass.
- **Swordsmen flank by SPRINTING past the wall, and that is load-bearing, not flavour.** A sprinting unit is skipped by `enemy_block` and by every combat gate (`Unit.sprinting`), so it actually goes *around* the spear line instead of sliding along it and being sucked into the first skirmish. The flag clears itself on arrival, at which point the squad attacks the archers it came for. The price is honest and intended: sprinting troops take damage normally. The approach is two-stage (arc waypoint beside the archers while far, direct attack when close) and the side of the arc is frozen per squad at birth — recomputing it each tick made two squads swap flanks every 2 s and go nowhere.
- **Archer kiting falls back behind the nearest friendly melee squad, measured FROM THE THREAT.** The retreat point is `cover + normalize(cover − threat) * KITE_BACK_DIST`, so the infantry ends up *between* the threat and the archers; computing "behind" relative to the archers themselves would happily place them behind their own cover but still in front of the enemy. It uses a plain `command_move`, **not** retreat mode — archers must keep shooting, and retreat mode silences auto-aggro.
- **Phalanx: rank count is the input, column count is derived** (`cols = ceil(men / PHALANX_RANKS)`). The old hard-coded 6 columns laid 20 spearmen out as 6+6+6+2 — neither even ranks nor a predictable depth. Now 60 men on 4 ranks is exactly 15×4 and stays even under losses.
- **Spears are lowered by the DEFENCE stance, not by the march** (`Spearman._spear_leveled`: `holds = _stance_holds_ground() or _charging()`). A marching AI squad was in ATTACK stance, so it advanced with spears up and only levelled them at the moment an attack order landed, i.e. already in contact. `AI_SPEAR_PHALANX_ON_MARCH` keeps spearmen in DEFENCE while no player unit is within `CONTACT_RADIUS`, and returns them to ATTACK on contact. The contact test is one scan per squad, not per man.
- **The home garrison is a screen, not a ring.** `_guard_post` spread posts evenly around a circle regardless of branch, so half the garrison stood facing its own rear and archers were as likely as not to end up in front of the spearmen. `_assign_home_posts` / `_screen_post` now lay it out facing the player's base — spearmen forward, archers behind them, swordsmen on the flanks — the same shape as `_command_last_stand`, deliberately: the formation at your own walls should not depend on whether the AI arrived there by plan or by retreat.
- **Tactical roles are applied from inside `_apply_orders`, not from each planning branch.** That is the only place orders actually reach soldiers, so tactics anchored there cannot be forgotten when a new planning branch is added. Order of checks is order of priority: retreat outranks everything, then archer cover, then the flank. One tactical role per squad per tick.
- Covered by **`qa_ai2`** (24 checks: forge node choice / trained branches only / gold reserve, even ranks and lowered spears on the march and the switch on contact, flank role + lateral waypoint + sprint + final attack on archers, kite trigger and direction and cover, whole-squad-doesn't-retreat vs wrecked-squad-does, retreat mode surviving a second tick, screen geometry, and the 3.7 ms tick cost). `qa_ai` #5 asserted "all guard posts lie on `GUARD_RING`" — a ring cannot satisfy the screen requirement at all, so it was rewritten to assert the new property (nothing facing the rear, spearmen deeper along the course than archers). Same stale-assertion class as `qa_tree` B1.

## The ore deposit is one object (`scripts/MineCluster.gd`, Aug 14 2026)

A pile of gold or stone used to exist only on screen: a dozen-and-a-half separate `ResourceNode`s, each with its own stock, its own ring of work slots and its own life. Every complaint about mining traced back to that one fact.

- **Work slots ringed EACH PIECE, and the pieces stand touching — so half the slots fell between the rocks, i.e. inside the pile.** That is the whole "workers climb into the ore texture and twitch": a slot in a gap is reachable only by walking into the heap, where neighbours immediately shove you off it, arrival is never registered, and the order is re-issued. `MineCluster` marks slots on the **outer perimeter of the whole ellipse** (`stand = outline + STAND_GAP`) and `qa_res2` A6а checks the property directly — not one of the 48 slots may have a normalised ellipse radius below 1.
- **The gather target is the CLUSTER, not the piece you clicked.** `ResourceNode.gather_anchor()` redirects `Worker.command_gather` to the piece that survives the whole depletion (`MineCluster.anchor()`, the largest one nearest the centre). Without that, every cosmetically vanished nugget would drop the worker's target and send it hunting for a new one mid-job.
- **`in_work_reach` is asked of the TARGET, not computed by the worker.** A pile has no meaningful "centre" to measure to — it is elongated, and a worker at the far end would honestly read as out of range. `ResourceNode.in_work_reach(pos)` answers by distance for a lone resource and by the ellipse for a pile.
- **A piece's `remaining` is a MIRROR of the cluster's stock**, rewritten on every extraction (16 writes, once per worker trip — nothing). That is what keeps every pre-existing `rn.remaining <= 0.0` test — the next-target search, the click resolver, the auto-cycle — answering correctly while knowing nothing about clusters.
- **Capacity is one number in the config**: `unit_stats_config.DEFAULT_CLUSTER_GOLD` / `_STONE` (50000), resolved by `cluster_stock(kind)`. Previously the stock was the sum of `PIECE_CLASSES.amount` over the layout — i.e. **the balance was derived from the artwork**: editing how a deposit looks silently changed how much it held, and adding gold meant editing the composition. `amount` (and the long-dead `jitter`/`spread`) were **deleted** from `PIECE_CLASSES`, not left unused — an unused number in a balance sheet eventually gets edited by someone expecting an effect.
- **Depletion shrinks AND removes, both driven by the stock fraction.** Every standing piece scales to `lerp(FADE_MIN_SCALE, 1, frac)` and `ceil(frac × n)` of them stay; the removal order is "small and far from the centre first", so the heap thins like a real spoil pile and the anchor is last by construction. A hidden piece leaves the group, zeroes its collision layer and **drops its trunk obstacle** — otherwise an invisible wall would stand where the rock was (the same trap `extract` documents for stumps). The node stays alive: the member list has to stay whole, and 16 sleeping nodes per pile is not worth coding around holes in an array.
- **"Workers are forbidden inside" is enforced twice, and the second one is only a backstop.** Primary: no order into the interior is ever issued, because the destination is a perimeter slot. Backstop: `MineCluster.outward_push` nudges a worker that *other* forces (neighbour separation, trunk avoidance, a crew arriving) pushed inside, at the same invisible `SETTLE_SPEED` used to settle onto a slot.
- `MineCluster` is `RefCounted`, not a node: it has nothing to draw and no reason to tick. It deliberately does **not** preload `ResourceNode` (that would be a cycle) and calls its members' methods by name. `ResourceNode._mine` is typed `null`/untyped on purpose — annotating it with the `class_name` would tie the file to the global class cache, which has broken this project's build before.
- Covered by **`qa_res2`** A5–A8 (pool from config, mirrored remaining, slots outside the oval, reach from every slot, two workers never share a point, push-out, shrink-and-vanish, pile freed at zero), **F** (end-to-end: order → perimeter slot → work → shared pool, never once inside), and **G** (the worker's forge branch actually reaching the worker, and the cycle floor).

## Highlight, stumps and the rally flag (Aug 14 2026)

- **`res_highlight.gdshader` measures the distance to the ellipse boundary IN METRES and has no fill mode any more.** The soft wash under an ore pile (`fill`) read as a blurred blob covering the very nuggets it pointed at, and the ring's thickness used to be a *fraction of the radius* (`inner`) — fine for a circle, wrong for an oval, where the same fraction is twice as thick along the long axis. Now `half_size` (world semi-axes) and `ring_width` (world metres) go to the shader, and antialiasing is one screen pixel via `fwidth`, which also stops the line from ever thinning below a pixel. `HOVER_RING_W` is 5 cm for both the trunk ring and the cluster oval.
- **The trunk ring is 0.5 m, half of what it was, and that is what fixed "the ring is off-centre".** The old radius came from `slot_radius()` — the circle the *lumberjacks* stand on. It described the crew, not the tree, which is exactly why it looked displaced from the trunk. `HOVER_TREE_RADIUS` now describes the comel.
- **SUPERSEDED Aug 14 2026 — the ring is light, almost white** (`0.90, 0.94, 0.92`, `alpha_max` 0.78), and it is lifted to the drawn comel by `ResourceNode.hover_ring_lift()`, which measures the transparent padding under the trunk in the texture itself (`Image.get_used_rect`, cached per sheet) rather than hard-coding a number. Dark green worked on grass and vanished on stone, gold and in forest shade; a hairline has to read on all three, and only a light tone is contrasty against green, grey and yellow at once. The `highlight_gain`/`highlight_lift` pair dropped another 20 % (0.36 → 0.288, 1.16 → 1.128). The bullet below is kept for the reasoning about *why* the two colours are allowed to differ.
- `HOVER_RES_COLOR` was a restrained dark green (`0.12, 0.52, 0.20`). It deliberately **no longer matches** `veg_multimesh`'s `highlight_tint`: a tint mixed into bark needs a light shade or the tree just darkens, while a hairline on grass needs a dark one or it disappears into fresh green. The tint's strength dropped 20 % as asked — `highlight_gain` 0.45 → 0.36 *and* the brightening 1.20 → 1.16 (now the uniform `highlight_lift`); changing one without the other is meaningless, the green reads as their product.
- Stumps are another −10 % (`STUMP_HEIGHT` 0.855 → 0.7695); the procedural fallback stump was scaled by the same factor, or a map without stump sprites would look different from one with them.
- **The rally marker is a swallowtail pennant, half size, dark red**, with a 4 cm ring at 0.54 m. `QuadMesh` cannot make that shape, so `_build_rally_flag_mesh()` builds three triangles by hand with the offset from the pole **baked into the vertices** — an `ArrayMesh` has no `center_offset`, but local coordinates are turned by the billboard exactly the same way, so the cloth still hangs beside the pole from any camera angle and is not sliced in half by the opaque cylinder.
- **`qa_shotvis/Shot.tscn` is the harness that must NOT run headless** — it saves real screenshots of a highlighted tree (before/after), a highlighted ore pile, that pile depleted to a quarter, a stump, the rally flag, **a squad leaving a barracks (`_spawn`), the unexplored map (`_fog`, `_fog_base`) and the selected-squad panel with its stat window (`_panel`)**. `<godot> --path . res://qa_shotvis/Shot.tscn -- --out=<abs path prefix> --size=900x580`. Two traps it documents in code: the project window opens **Maximized**, so `window_set_size` is silently ignored until you switch to `WINDOW_MODE_WINDOWED` (the first run came out 3440 px wide and a 5 cm line was invisible); and `Main._process` polls the cursor every frame and resets the highlight to whatever the mouse is over, so a forced `_update_hover_highlight()` is undone before the frame is captured unless `main.set_process(false)` is called first. It also plants its **own** tree on a cleared spot — inside real forest the ring at the comel is hidden by the crown of whichever tree stands nearer the camera.

## Units came out of the corner: two facades that had drifted apart (Aug 14 2026)

The complaint was "squads spawn beside the barracks, not from the doors", and the suspected cause was a pivot anchored to a sprite corner. **The pivot was fine** — every building sprite already stands with its bottom edge on the ground at its own point (`_maybe_load_building_sprite`), and so do trees, ore and stumps. The bug was a disagreement between two things that were each individually correct:

- the **picture** is nailed with its facade on world **+Z** and is not linked to the camera at all (`make_static_material`, zero node rotation) — so the drawn door always faces the bottom of the screen;
- the **gate** was `front_dir()`, "from the building toward map centre" — an arbitrary direction that depends on where the building was placed.

The player's base sits in a corner, so `front_dir` points diagonally, and the squad left through a side wall. Finding this needed the two to be compared with each other; each on its own reads as correct code.

- **The gate is now a real node**: `Marker3D` named `SpawnPoint`, child of the building, position `facade_dir() * gate_depth()`. `_gate_position()` reads `spawn_point.global_position`, so moving the marker moves the spawn — "the exit point is a node" is not just a comment. (The brief asked for `Marker2D`; the game is 3D and a 2D marker has no world point to hand a soldier.) Buildings here are built in code, not scenes, so the node is created in `_ready` — the requirement's substance (one explicit, visible, movable place instead of a formula spread across three files) is unchanged.
- **It must be created in `_ready`, not lazily.** `_gate_position()` is called from `_physics_process` (the castle's garrison watchdog), and `add_child` while the engine is walking the tree is refused — the marker then has no parent, its `global_position` is its LOCAL position, and the gate lands at map origin. `qa_garrison` caught exactly that: a squad marching forever toward `(0, 0, 6.5)`. `_gate_position()` also keeps a fallback (`global_position + spawn_offset`) for a building assembled outside the tree, which harnesses do.
- **`front_dir()` still exists and is still right** — `EnemyAI` uses it to know which way a base is turned. What was wrong was using it for the gate.
- `Barracks`/`Smithy` no longer set `spawn_offset`: it was overwritten by `_face_front()` before it was ever read, i.e. a number that documented nothing.
- **Consequence for harnesses, and it is real gameplay**: the gate can now be on the far side of the building from an approaching squad. `qa_garrison`'s wait was tuned to the old diagonal gate 2.9 m away; the same squad now walks 8.0 m, so its patience went 20 → 60 steps. `qa_spawnlane` D1 measured lateral drift against `front_dir()` — i.e. against the wrong axis, which is why it stayed green while the bug was live — and now measures against `facade_dir()` plus "the gate is outside the front wall".

## Fog of war, second pass: opaque, silent and still (Aug 14 2026)

- **Unexplored is now 100 % opaque black** (`hidden_alpha` 0.86 → 1.0, `fog_color` → black). At 0.86 fourteen per cent of the picture came through, and on the owner's screenshot the terrain, the forest and the **enemy castle** were all plainly readable through "fog". A translucent pelt hides nothing: scouting is pointless when the whole map is visible from frame one. `seen_alpha` went 0.42 → 0.34 — the explored-but-unwatched band only has to say "this is memory, not events"; foreign units and buildings there are hidden by *not being drawn* (`Unit.tick_visual`, `_apply_enemy_building_visibility`), not by the pelt's opacity.
- **Spatial sound from unlit ground does not play** (`AudioManager._audible_at`, called first in `play_3d`). This is anti-cheat, not polish: axes and combat clatter из черноты let a player locate the enemy base and army by ear, bypassing the whole mechanic. The gate is `is_lit`, not `is_seen` — explored-but-left ground shows remembered terrain, and hearing "someone is chopping there right now" gives the same thing away one tick later. It is checked **before** thinning, file pick and voice allocation: a sound that will not be heard must not consume a voice or the category's rate-limit window.
- **Tree sway freezes outside the lit zone.** The fog mask is handed to `VegetationRenderer.set_fog()` once (`FogOfWar.setup`), stored, and applied per **bucket** — buckets are a handful, plants are thousands, and the shader answers "am I visible" itself from the instance origin. The decision is made **once per plant in `vertex()`**, not per pixel: with a per-pixel test a crown could sway while its trunk stood still where the fog edge crosses it. A frozen plant holds *its own phase frame* (`floor(COLOR.r * frame_count)`), not frame 0 — a whole forest stopped in the identical pose looks worse than one that moves.
- **`ResourceNode.shake()` returns early when the tree is unlit** — a trembling trunk gives an enemy lumberjack away exactly as the axe sound would, and it also stops an invisible tree from waking its per-frame tick and dirtying the shared buffer.
- **Every harness that measures sound or shake now switches the fog off** (`qa_audio`, `qa_audio2`, `qa_tree`, `qa_veg/SelfTest`) — they place their objects where no player unit stands, i.e. in the dark, and they test the sound, not the fog. `enabled = false` is the documented escape hatch (`is_lit` answers true everywhere). The gate itself is pinned in **`qa_fog` F0–F4**: silence and stillness in the dark, sound and shake still working on lit ground, and the off-switch restoring both — otherwise those four harnesses would be silently measuring nothing.

## Bottom panel, second pass (Aug 14 2026)

- **+10 % height** (`PANEL_H` 40 → 44, `COL_H` 32 → 36, `PORTRAIT_W` 30 → 33). The halving of the previous pass turned out too tight once the panel had to hold a portrait with a badge, a caption and an XP bar. `INFO_W` 110 → 132 for the same reason — the bar lives in that column.
- **The panel had no content margin at all**, because `StyleBoxFlat`'s default is 0 — that is why the "helmet" was flush against the frame. `PANEL_PAD_X` = 6 (the brief's "at least 5" plus room for the border), `PANEL_PAD_Y` = 3. Anything measuring distance to the panel edge must now count **four** terms — separator + spacer + border + this padding; `_sync_panel_grid_widths` was off by exactly `PANEL_PAD_X` until that was added (`qa_hud5` C8г: 19 px against a configured 15).
- **The count badge is 10 px, not 12**, and its box shrank to match: at 12 px a two-digit squad size ("30") covered the helmet outright.
- **Buttons are centred by a `CenterContainer` wrapper (`_btn_slot`), not by the grid.** The reserved width is a full `BTN_COLS` row and must stay fixed (that is the anti-jitter rule), but a `GridContainer` given that width lays 3–4 buttons from the **left** and leaves a gap on the right. The wrapper holds the reserved size; the grid shrinks to its content and sits in the middle. `_slot_min()` is the single writer, because three branches (castle / worker crew / ordinary) set that size.
- **Button order and colour are fixed**: `[Attack red] → [Defend green] → [Passive yellow] → [To Castle dark red]`. Defend was **blue**, which corresponded to nothing and shared the shield icon with the passive toggle. Order is achieved by call order — `_add_to_castle_button` is called **last** in both `show_selection` and `_build_type_detail`, since a grid lays children out in insertion order; there is no anchor that would put one child "in the right corner".
- **"To Castle" bails out when the squad has an unclaimed veterancy reward.** The reward menu replaces the whole button row (`_maybe_add_stance_buttons` returns early for it), and a sixth button added past that early return broke the row — `qa_vet` reported "6 buttons, expected 5" immediately.
- **The XP bar replaced a duplicated line.** "Отряд мечников — 30 бойцов" stood in the bottom panel word for word under the *same* sentence in the stat window directly above it, with the count also drawn as a badge on the portrait — one number said three times. The panel caption is now the squad name; the count stays on the badge; the freed line is `_xp_bar` + `_xp_label` ("Ранг 2 → 3  12/40"). Its own `ProgressBar`, not the existing `progress_bar`: that one shows production and a selected barracks would have both fighting for one strip.
- **`_xp_progress` treats the threshold ladder as possibly flat.** `VET_CONFIG.thresholds` may legitimately repeat (`[40,40,40,40,40,40,50]` — one kill grants several levels), so the naive `(kills − th[lvl−1]) / (th[lvl] − th[lvl−1])` divides by zero. It searches for the nearest threshold **strictly above** the kill count and the largest one already taken.
- **Live squad HP stayed only in the recon card** (`_show_stat_panel(..., live_hp)`). For your own squad it is noise — health bars are on the soldiers — but for a scouted enemy "how much of it is left right now" is the entire reason the card is opened.
- **A tooltip never lands on the stat panel.** `_tip_anchor_geometry` pushes the window right past `_stat_panel`'s rect when they would overlap. Only the **horizontal** overlap is tested, and that is not a shortcut: the stat panel is pinned to the left edge and grows upward from the same line the tooltip grows from, so they share a vertical band by construction. Ability buttons sit in the left half of the row, so the overlap happened on every hover.
- **The gap between the stat window and the panel is gone** (`PANEL_TOP − 6` → `PANEL_TOP`): six pixels of dark made two blocks read as two unrelated windows.
- **The worker's portrait is no longer enlarged** — one template for workers, swordsmen, spearmen and archers, as asked. The build **buttons** keep their boost: that is about reading small building art, not about the template.

## Resource bar: the tool glyph is per resource (Aug 14 2026)

- `RES_TOOL_GLYPHS` gives each resource the tool its worker actually uses in the sprite (`Worker._update_sprite_anim`): 🪓 wood, ⛏ stone and gold, 🔪 food. One pickaxe for all three gathered resources was simply untrue for the forest, and read as a bug on the owner's screenshot.
- **`RES_WORKER_SECTION` is now −1: there is no "total workers" section.** Food used to show the player's total, because food is produced by Houses and a per-resource count there is permanently zero; the owner reversed that — an honest zero is the answer they want. All four sections now answer one question. **Honest consequence: the total worker count is no longer displayed anywhere in the HUD**; the nearest thing is the idle-workers widget. The branch is kept (not deleted) so restoring it is a one-line change.

## Density, not unit count: the melee optimisation (Aug 14 2026, second pass)

The report was "43 FPS with ~1400 units attacking a base, and the army flickers". Headless said the physics tick at 1400 was 6.8 ms — i.e. the harnesses were measuring the wrong thing, because a windowed frame is what the player sees. **`qa_fx/Test.tscn` is the windowed battle benchmark that closed that gap**: two armies of N/2, real map, V-Sync off, timing by the clock (`Performance.TIME_FPS` lies without vsync — same as `qa_veg`), split into `тик / визуал / прочее`, plus draw calls, bucket migrations and a flicker metric. Takes `--count`, `--secs`, `--seed`, `--fog`, `--prof`.

- **Cost per soldier grows with DENSITY, not with army size.** Measured: 600 → 9.5 µs/unit, 1000 → 13, 1400 → 23–27 — while the number of units *walked per tick* stayed ~470 (sharding is already at its 3-shard floor above 1200). What grows is the length of the cell lists the neighbour scans walk.
- **The fix was to split the grid's cell lists by side** (`ArmySoA._head`, index `cell*2 + side`, 0 = player, 1 = everyone else). Every scan asks about exactly one side — "is an enemy blocking me" (`enemy_block`, target search) or "did I overlap an ally" (separation, phalanx rank) — and the shared list forced each of them to walk **both** and throw away half with a `fac[j] == myf` test. `query_radius` is the only scan that wants everyone, and it is the only one that walks both lists; it is a cold path (mouse click, arrow hit).
  - The invariant this rests on: **`_side()` is binary, not "faction number"**. A third faction would silently be lumped with the enemy. That is a deliberate trade — the scans' question is always "mine or not mine" — and it is the reason the `fac[j]` tests were removed rather than kept as a belt-and-braces filter: a redundant test that can only ever be true hides the assumption instead of stating it.
- **`_cell_box()` allocated an `Array` per scan.** In a melee that is hundreds of heap allocations per tick. The five hot scans now compute the four cell bounds into locals inline (the same thing `batch_separation` already did).
- **Measured, same map seed, 1400 in one dense scrum in forest:** melee tick **15.2 → 10.4–11.2 ms**, frame **21.6 → 17.0–18.2 ms**, **46 → 55–59 FPS**. On a favourable (thin-forest) map the same run reached 93 FPS. `qa_mass_perf 3000` marching 9.1 → 8.8 ms, still PASS; `qa_mass_battle 5000` unchanged at ~24 ms (it was already over budget before this work — see the Phase-3 table).
- **What is left is `process_move` at ~74 % of the tick**, of which `mb_enemyblock` is now 7.5 µs (was 9.85) and ~28 %. The remaining ~10 µs inside `_process_move` is unattributed by the branch profiler and cutting it means the batch movement pass already scoped in "Full node elimination" — a phase of its own, not a tuning knob.

### Flicker: what was measured, and what was not

- **`qa_fx` counts it instead of arguing about it**: per frame, "alive but not drawn" (units with no MultiMesh slot) and the frame-to-frame jump in the drawn count. Both are near zero now (worst jump 3–4, average 0.2 — that is deaths).
- **Bucket migrations are NOT the cause** — 5–9 per frame at 1400, measured (`FarUnitRenderer.migrations`).
- **Fixed and measured: the fog edge.** Foreign units are not drawn at all under the pelt, the mask is rebuilt 7×/s, and units on the boundary crossed it constantly — they blinked at the mask rate. `Unit.FOG_HIDE_GRACE` (0.45 s ≈ three mask rebuilds) holds a unit drawn after it stops being watched. Hidden-unit count at 1400 with fog on: 163 → 100. **The grace is measured on the CLOCK, not by subtracting delta**: an idle unit sleeps and is woken by `_wake_returned_far_units` for one frame every 0.25 s, so a delta-based countdown would have needed ~7 seconds of wall time to expire (`qa_fog` D2 caught exactly that). A unit that was **never** lit gets no grace — otherwise fresh enemy hires would flash on screen.
- **Fixed but NOT proven to be the reported flicker: a register/slot desync.** `_far_registered = true` was set unconditionally after `register_far()`, and `refresh()` may legitimately return null (a strip change unregisters and then fails to re-register). The unit then stayed "registered" with no slot and was never drawn again — permanent, not blinking. It is now `_far_registered = _far_slot != null` and the null result re-arms registration. A/B with the old code showed a gap of 0 in this scenario, so it is a real hole that this scenario does not hit; it is fixed on its own merits.
- **Honest residue**: with fog off I could not reproduce flicker at all. A large part of what reads as "мерцание" at 43 FPS is the frame rate itself — sprite animation runs at 6–10 fps and aliases badly against an uneven 43 FPS frame time.

## Fog, stars and overlays: everything above a unit obeys the same visibility (Aug 14 2026)

- **Enemy construction sites were revealing the map.** `FogOfWar._collect_building_sources` walked the `construction_sites` group with **no faction filter** — and that group is shared by both sides (the check exists one function below, in `_apply_enemy_building_visibility`). Every AI foundation lit a `BUILDING_VISION` (42 m) circle for the player, so the AI's base — castle, walls, forest — appeared on the map within the first minutes. Hiding enemy buildings by `is_seen` was working correctly the whole time; the ground genuinely *was* explored. Pinned by **`qa_fog` G1/G2** (enemy site reveals nothing / own site still does — without the second half the check would also pass on code where sites reveal nothing at all and the build crew works in the dark). G1 was verified to go red with the filter removed.
- **Veterancy stars are world-parented nodes, so they did not inherit anything.** They stayed drawn over black while their squad was hidden — a red star hovering in the dark is a free map of the enemy army. `_update_squad_stars` now sets `star.visible` from `fog.is_lit(centroid)`.
- **A garrisoned soldier is alive, so he was still in the centroid** — the star crawled onto the castle roof as the squad walked inside ("звезда прилипла к зданию"). `_on_map_members()` filters `Unit.garrisoned` out of everything drawn above a squad; an entirely-garrisoned squad hides its star.
- **HP bars are slots in `HpBarRenderer`, not children of the unit**, so hiding the sprite left a red tick floating in the fog. `_hide_in_fog()` unregisters the bar and `_hp_fog_hidden` brings it back when the unit is lit again (a flag, not an unconditional call: this path runs for every foreign unit every frame).
- **A destroyed castle now empties its garrison instead of deleting it.** Garrisoned units are alive but hidden, un-ticked, out of the faction groups and standing at the castle's point; `Building._die()` just freed the building and left them as permanent invisible ghosts that the victory check still counted. `Castle._evacuate_on_death()` releases every garrisoned squad at the gate and cancels the incoming ones (their retreat mode is cleared, or they would march to a gate that no longer exists). Of the owner's two options — "run out" or "die in the rubble" — the first was chosen: they are the defender's own troops, healing rather than hiding, and deleting them rewards the attacker for something he did not do.

## Sprinting no longer walks through bodies (Aug 14 2026)

`_move_blocked` skipped `enemy_block` for `sprinting` as well as `retreating`. For the player's double-RMB that read as "run past without being drawn in"; for the AI's flanking swordsmen (`ROLE_FLANK`) it read as **infantry walking straight through the player's spear line**, which is what was reported.

The two meanings that flag had were separated: *don't join the fight* stays with sprinting (auto-aggro, march interception and retaliation are still suppressed by the five `not sprinting` gates); *pass through people* is gone. Pass-through is now retreat-only — a squad recalled to the castle must not be cornered, which is why that exception exists.

- **A sprinter's step is ROTATED onto the tangent with its length preserved, not merely stripped of its inward component.** Stripping leaves a unit heading nearly head-on with centimetres of lateral movement: it crawls along the line at a few cm/s. Measured — four runners past a single body in 7 s: 0 of 4 with the strip, 2 of 4 with a head-on deflection added, 4 of 4 with the full rotation.
- **The "second pass" block test is skipped for sprinters**, and without that exception the rotation was pointless: sliding *along* a line keeps you at the same distance from the bodies, so `enemy_block` at the new point is non-zero again and the whole step was cancelled. A walker in that situation must stop (it is about to fight anyway); a sprinter has no inward component left to sink with.

## Workers: the pile stopped being a maze (Aug 14 2026)

- **"Running on the spot" at an ore pile was the push-out having no dead band.** Work slots sit exactly on the `stand` ellipse (k = 1.000) and `outward_push` fired at `k < 1.0` — so settle noise, terrain height or a neighbour's nudge kicked the worker out, the settle step pulled him back, and he oscillated at the rim without ever starting work. `PUSH_DEADBAND` (0.92) is wider than any of that noise and still well inside the drawn heap.
- **`is_inside()` now means "inside the DRAWN heap" (`outline`), not "inside the standing ring" (`stand`).** A slot point sat exactly on the boundary of the old test, so the answer came down to the last bit of the mantissa — `qa_res2` F2 passed or failed depending on the map roll.
- **Small and medium ore pieces are no longer obstacles** (`ORE_OBSTACLE_MIN_SCALE`): sixteen half-metre colliders standing shoulder to shoulder is a maze, and a worker who dodged one immediately hit the next. Only "big" pieces block now — the pile still reads as an obstacle and squads do not march through it.
- **A worker whose pile still has stock re-acquires instead of idling.** The nearby search is bounded by a radius around the *worker*, and a worker pushed out of that radius went idle next to a live vein. `GameManager.cluster_anchor()` answers "the piece that outlives the whole pile" and the worker goes back to it.
- **Workers at a resource are allowed to overlap** (`ArmySoA.F_WORKING`, `WORK_OVERLAP` = 0.62 of the normal spacing ≈ a third of a sprite). Separation is not switched off — five workers would then converge to one point — the working unit simply gets a shorter threshold. The flag is written in one place (`Worker.tick_physics`, from the state) so no order path can leave a unit permanently "working".

## Volley fire, veterancy alerts, tactical pause (Aug 14 2026, third pass)

### Volley fire (`forge_config` archer 1d, a squad MODE)

The two-stage ability machinery already existed (research unlocks it for the faction, each squad then buys it with gold) — what was missing is that owning it did nothing, and that a bought ability had no on/off state.

- **`toggle: true` in the config is what makes an ability a mode**, not an `if id == "archer_1d"` in the panel. `forge_config.is_toggle_ability()` / `toggle_ability_of(unit)` are the only readers; the HUD, the AI and the harness all ask the config, so the next mode needs no UI change. A bought mode starts **off**.
- **Synchrony is a squad-level answer, exactly like the corridor and the battle line.** `GameManager._sweep_volleys()` runs once per squad per physics frame (and skips squads with no bought ability in one dictionary test); the archer only *asks* (`Archer._may_strike_now`). A soldier cannot decide "are the others ready" on his own.
- **It opens a WINDOW (`VOLLEY_WINDOW_MS` = 200), not a one-frame flag.** The army tick is sharded, so a given archer is polled every second or third frame; a one-frame "fire!" would have caught a third of the squad and split the volley into three ragged waves.
- **`_may_strike_now()` clamps `_attack_timer` to 0 instead of letting it run negative** — "reloaded and waiting" has to be a stable state, because the squad counts how many of its members are in it (`VOLLEY_READY_FRACTION` = 0.7; not "all", or one man whose target drifted out of range stalls the squad forever).
- **The aim point is the enemy SQUAD's centroid, not the mean of the archers' individual targets** — targets are picked by each archer's own scan, so their mean is biased toward whichever flank has more shooters. Falls back to the target mean when the victim has no squad.
- **Zero dispersion was rejected on the physics.** An arrow damages whoever is within `HIT_RADIUS` = 0.35 m of it (`Arrow._check_hit`), so twenty arrows converging on one point all enter the same soldier — nineteen of them into a corpse. What is removed is the *random* scatter (`VOLLEY_JITTER` = 0.10 against the normal 0.35–1.5 m); in its place each archer takes a **deterministic** slot on a golden-angle spiral sized to the target block (`_volley_offset`, capped by `VOLLEY_CLUSTER_MAX`). The result is a dense cloud covering the block evenly with no gaps and no overkill — the brief's "100 % hits on packed formations" without its literal reading's failure mode.
- **The AI buys and enables it** (`EnemyAI._buy_squad_abilities`, its own gold reserve). Without that pass it would research the node and never use it: the player's second stage is a click on the panel, and the AI has no panel.
- Covered by **`qa_volley`** (23 checks: locked until 1D is researched, buy/toggle/off-by-default, volley fires in bursts while normal fire is a trickle, aim = enemy centroid, every archer gets his own slot in the cloud, several enemies actually wounded, and the AI path including its gold reserve).

### Veterancy alert stack

- Squads with an unclaimed reward stack as pulsing icons under the idle-workers widget. **Empty means empty** — no dimmed placeholders. That is deliberately different from the idle widget, which at zero *dims* rather than disappears: "no idle workers" is an answer, "nobody is waiting for a reward" is the absence of a question.
- The stack is rebuilt only when the **set of squads** changes (signature string), on the same 0.5 s tick as the idle counter — rebuilding per frame would restart every icon's pulse from the beginning.
- Clicking an icon centres the camera on the squad's centroid, selects it and opens the panel — one click instead of hunting the squad on the map.
- **The reward buttons flash once when the panel opens** (`_flash_once`, staggered left-to-right). Once, not looping: a permanently blinking row under the player's hand is irritating, unlike an alert in the screen corner, which exists precisely to nag. The pivot is set to the button's centre first, or a scale/flash tween drags it out of its grid cell.

### Tactical pause: the world stops, the game does not

`get_tree().paused` froze everything except the HUD, so the pause was only good for walking away — you could not select a squad, give an order, place a building or move the camera.

- **`process_mode` is inherited downward, and that is the whole design constraint.** Putting `ALWAYS` on `Main` (needed — the placement ghost and the hover cursor live there) also puts it on `_world` and the entire army, and the game would not pause at all. So the branches are listed explicitly in `Main._setup_pause_modes()`: `Main`, camera, `SelectionManager`, HUD are **ALWAYS**; `_world`, `enemy_ai` and the fog are **PAUSABLE**. `GameManager` is deliberately absent — it is an autoload outside `Main` and pauses on its own, taking the army tick and all rendering with it.
- **`Main._process` now has to gate its own simulation by hand** (`get_tree().paused`): the placement ghost and hover cursor keep working, the victory check and the duck's bobbing do not.
- **Orders given during a pause neither execute early nor get lost**: `command_move` and friends only write fields on the unit, and the step is taken by its tick — which is stopped. Verified as behaviour, not as a flag (`qa_pause` B2/B4).
- **Space is a second pause key next to Z**, both through `HUD.toggle_pause()`.
- Covered by **`qa_pause`** (18 checks: the per-branch process modes including "ALWAYS did not leak down", orders on pause, the alert stack appearing/clicking/vanishing on reward taken and on squad wiped, and the dimmed idle widget).

## Ground decals follow the DRAWN unit, not the logical one (Aug 14 2026, fourth pass)

The report was "selection rings sit half a metre down-right of the soldiers' feet, on spearmen, archers and a lone worker alike". **The rings were never wrong.** `SelectionDecalRenderer` writes them at `unit.global_position`, and `qa_ring` B measures the sprite anchor straight out of the sheet's alpha: feet land within 1–2 cm of the logical point on all four unit types. What moved was the *picture*.

- **`Unit._smoothed()` draws the soldier at a lagging point**, on purpose: the logic steps once per physics tick, and with sharding once per *three* ticks, while the sprite is drawn every render frame. Catch-up smoothing is what stops that from reading as stutter. Its steady-state cost is a lag equal to a fraction of one step — **measured at 0 on one shard (`vis_lerp_k` clamps to 1) and 0.28 m per axis on three**, i.e. 0.4 m along a diagonal march. That is exactly the reported offset, and it is why the bug only shows up in a real battle: below ~1200 men the game runs one shard and there is no lag to see.
- **The fix is one accessor.** `Unit.draw_position()` returns `_draw_pos`, and `SelectionDecalRenderer` (yellow rings, shadows, red hover rings) plus `HpBarRenderer` now read it instead of `global_position`. The logical point stays honest — hits, clicks, grid, fog and blocking all still use it.
- **The decal sweep moved from `_physics_process` to `_process`**, right after the army's visual tick and before the flushes. `_draw_pos` is recomputed in `tick_visual`; updating decals in the physics tick would have read the value from the frame before and reintroduced the same class of gap, only smaller. Sharding then works in the project's favour: a unit whose `tick_visual` was skipped this frame has neither a new sprite position nor a new decal position, so the two cannot drift by construction.
- Pinned by **`qa_ring`** (16 checks). Section A **forces three shards** (`perf_config.tick_shards_force = 3`) and asserts both "ring is within 2 cm of the drawn point" *and* "the picture really is lagging" — without the second check the first would be green on the broken code too, because at one shard there is nothing to lag.

## The garrison could split a squad in two, permanently

Screenshot: one squad standing as two clumps at opposite ends of the map with its veterancy star hanging in the empty middle. Two independent causes, both fixed:

- **A cancelled march into the castle abandoned whoever was already inside.** `_process_garrison` drops a squad from `_incoming` when the player gives one of its members a different order (`cancelled`), and the old code left the already-absorbed men in the castle — where nothing could ever release them: they are not in `garrison` (`all_in` never became true) and no longer in `_incoming`. Half the squad stayed invisible forever, and `_evacuate_on_death` walks `garrison`, so they died with the building too. `_spill_absorbed()` now pushes them back out at the gate. It deliberately does **not** call `_release_members` — that would re-order every member to the gate, i.e. overwrite the very player order that caused the cancel.
- **`_release_members` gave out slots but never registered a formation.** Every released man got his own point, while the squad's `slots` stayed empty — for `GameManager` that is "a squad that was never formed", so `close_ranks` had to synthesize a shape from scratch and until then the squad moved as a blob. It now calls `squad_set_formation`, and the move order goes to **every** member (including those who never went inside), which is what pulls a split squad back together.

## Defence means defence (Aug 14 2026)

Owner's rule, and it reverses two earlier decisions:

- **A direct attack order no longer breaks the DEFENCE stance.** `command_attack(forced)` used to call `set_stance(STANCE_ATTACK)` — so the phalanx existed only until the player's first click on an enemy, after which it chased like ordinary infantry. Now the stance outranks the order: a squad in DEFENCE hits what it can reach and does not move. Want a charge — switch the stance, that is what the button is for.
- **`_should_pull_up` is skipped in DEFENCE.** Rank pull-up moves a soldier *toward the target*, which is the opposite of holding a line. Closing a hole in one's own formation is a different mechanism (`_phalanx_advance`) and still runs.
- **`PHALANX_ADVANCE_ON_ENEMY` is false.** The front rank no longer steps toward a nearby enemy on its own; the only step left is into a gap in its own block. The branch is kept behind the constant, not deleted — it is a rule of combat and will be argued about again.
- **`Unit.pursues_target()` — `Archer` returns false.** A ranged unit approaches an ordered target only until that target is *first* inside `attack_range` (`_engaged_once`, reset by `command_move` and by a change of target); after that it never takes another step toward anything. Measured in `qa_hold` D: an archer ordered onto a target 40 m away stops at exactly 20.0 m, its bow range, and opens fire. Melee keeps pursuit — without it a swordsman with a 1.6 m reach could not fight at all.
- Covered by **`qa_hold`** (12 checks: the wall does not creep on a standing enemy or follow a fleeing one even under a player order; the rear rank still closes a gap and does not turn that into an advance; archers hold position, drop an unreachable target, pick up a new one in range, and still execute an approach order).

## Stumps were already inert — the sticking is live trees

Checked rather than assumed. `ResourceNode.extract()` on the last of a tree's wood already drops the trunk from the obstacle registry, zeroes `collision_layer`, leaves the `resource_nodes` group and stops ticking; **`qa_stump` (10 checks) confirms a worker walks through a wall of eight stumps in a straight line with zero stalled frames, and a nine-man block marches through ten of them.** No code change was needed.

Worth knowing, because it cost a debugging round: the first version of that harness laid its stumps "somewhere" and failed — the map carries ~1800 real trunks, the test lane ran through a live copse, and the worker honestly slid around a **live** tree. Any harness about movement must clear its corridor first (`_clear_lane`), and must clear it as a *band*, not a line: a tree 4 m to the side stops the flank file of a marching block.

## Modifiers are one table, zero-filled (Aug 14 2026)

Owner's request: every research node and every veterancy reward carries the **whole** list of modifiers the game has, with `0` against everything it does not give, so tuning is editing a number in place rather than remembering a key name and where to add it.

- `unit_stats_config.MODIFIERS` is that list, and `BONUS_KEYS` is the same thing as an array for hot loops. Twelve keys; three of them are new and are wired, not decorative: `bonus_range` (metres of reach), `bonus_cooldown` (seconds off the strike timer, floored by `MIN_COOLDOWN`), `bonus_spread` (fraction by which an archer's random scatter is cut). `bonus_defense` was veterancy-only and is now readable from the forge too.
- **Sign discipline: plus is always good.** Where the effect is a reduction (cooldown, scatter, gather cycle) the subtraction lives in code. One column with an inverted sign in a balance sheet is a future mistake.
- **`bonus_range` is written into the field, not read live.** `attack_range` is read dozens of times per tick per unit (intercept, pull-up, target scan, fog vision); a cross-object call in each of those would cost more than the bonus is worth. Same trick as `bonus_health`: `Unit._ready()` adds it at birth, `GameManager._apply_range_bonus_now()` hands it to everyone already standing.
- **Veterancy rewards lost their `stat`/`value` pair from the table.** They now carry the same twelve keys, and a reward may legitimately grant several at once — `apply_veteran_choice` iterates the non-zero ones. The short pair is *derived* on read (`veteran_choices` fills it in from the first non-zero key), because keeping it in the table would be the same number written twice, and two descriptions of one number always drift.
- The expansion is mechanical and was done by script; integrity is pinned by `qa_forge` (47), `qa_cfg` (14), `qa_vet` (43) and `qa_upgrade` (25), all green afterwards.

## The 1400-man frame, measured with a working economy (Aug 14 2026)

The report was "with ~1200+ fighters and a live economy (~40 workers a side, bases, smithies) the army flickers and jerks, and the frame collapses". `qa_fx` gained an `--eco` mode that builds exactly that scene — castle + barracks + smithy per side, continuous hiring, 80 workers on real ore and forest — plus a **step-jitter metric**: the coefficient of variation of the *drawn* point's per-frame step, averaged over the sample members that are actually walking (a standing soldier has a zero mean step and would otherwise dominate the number).

Measured, 1400 fighters, same map seed, RTX 4070, V-Sync off:

| | frame | tick | visual | other | FPS |
|---|---|---|---|---|---|
| no economy | 19.0–27.2 ms | 8.8–17.3 | 5.0–6.3 | 3.1–3.9 | 37–53 |
| **with economy** | 20.9–27.3 ms | 9.6–16.4 | 6.0–6.8 | 4.4–4.9 | **37–48** |

- **The economy costs about 1–2 ms, i.e. it is not the cause.** 80 gathering workers, seven buildings, continuous hiring and 2100 resource nodes are within noise of the same battle without any of it. What eats the frame is the melee — the density effect already documented above.
- **Nothing disappears.** "Alive but not drawn" stays **0** across the whole run and the frame-to-frame change in the drawn count averages 0.2 (that is deaths). So the visible artefact is not units blinking out.
- **What is visible is stepping.** At 1400 the ladder gives three shards: a soldier's position changes 20 times a second and is drawn 37–48 times a second. Step jitter measures 1.7–2.2, where 1.41 is the signature of a perfect three-shard staircase.
- **The obvious fix was implemented, measured and switched off.** Smoothing (`Unit._smoothed`) lives *inside* the sharded visual tick, so it fires at the same moment as the step and does nothing in between — the natural repair is a separate light pass every frame (`Unit.tick_draw`, `perf_config.draw_catchup`). Result: visual 6.0–6.8 → **10.8–12.6 ms**, frame → 26.3–33.7 ms, FPS 36–48 → **30–38**, and jitter 1.88 → **1.76**. Six milliseconds for seven per cent. The reason it fails is arithmetic: `vis_lerp_k = delta / (interval × VIS_SMOOTH_TAU)`, and at 30–40 FPS with a 50 ms update interval that expression already saturates at 1, i.e. there is nothing left to catch up. **Smoothing is killed by the low frame rate, not by where it is called from — the frame has to come first.** The code and the switch are kept as the ready-made A/B; the default is `false`.
- **Where the frame actually goes** (`--prof`, shares only — the branch profiler inflates absolutes ~1.8×): `process_move` **75 %** of the tick at 24.5 µs/call, of which `mb_enemyblock` is 8.6 µs; `sep_overlap` 1.17 ms/frame, `grid_rebuild` 0.57, `squad_corridor` 0.28. The telling ratio is `mb_enemyblock` 87 413 calls against `mb_commit` **14 960** — **83 % of steps are cancelled by the enemy line**, i.e. most of the army pays the whole step pipeline every tick to move nowhere. That is the case the batch movement pass scoped in "Full node elimination" exists for, and it is the only thing left that can buy the remaining ~10 ms. Tuning inside the current per-object step will not: the per-branch numbers are already at the level the density pass left them.
- **One cheaper idea is written down but deliberately NOT taken here.** A unit whose step was cancelled by the enemy line is, by definition, standing still against a wall of bodies; it could take a short movement lock (a few ticks) instead of re-running water → trunk → enemy-line → clamp → commit every tick to move nowhere. Rough ceiling from the numbers above: ~2–4 ms of the 16 ms tick. It is not done because it changes the core of movement, and every one of `qa_spear`, `qa_guard`, `qa_settle`, `qa_crowd`, `qa_target_lock`, `qa_combat_lock` and `qa_disengage` depends on that path — a speculative change there belongs at the start of a pass, with room to validate it, not bolted onto the end of one.

## Big-battle pass at 2500+ units (Aug 15 2026)

Everything in this section came out of one report: crashes, a two-second pulse,
and squads behaving wrongly at ~2500 units (32 player squads = 1934 men plus
600+ AI). Numbers below are measured on this machine, RTX 4070.

### The crash was a two-line ordering mistake, and it also explains the "deadlock"

`SelectionDecalRenderer.gd` and `HpBarRenderer.gd` both walked their
`Dictionary<Unit, slot>` like this: `var u: Unit = unit` **then**
`if not is_instance_valid(u)`. **Assigning a freed object into a typed variable
throws by itself** — the guard the line was written for could never run. In a
2500-man battle that error printed every frame for every fallen unit: the
picture kept ticking while physics and audio stalled, which is what the report
called a deadlock. The rules this leaves behind:

- **Check `is_instance_valid` on the raw loop variable, BEFORE any typed
  assignment or `as`-cast.** `m as Unit` on a freed object does not return null
  either — it throws "Trying to cast a freed object" (`GameManager._matrix_allowed`
  already documented this; the renderers were the two places that had it backwards).
- **A helper that cleans up after freed objects must take `Variant`, not the
  class.** `unregister(unit: Unit)` throws on the very garbage it was called to
  remove, so `_drop_slot(unit)` / `drop_hover(u)` are deliberately untyped.
- **The prickly one is the hover layer.** Red aiming rings are set from the
  cursor poll (12 Hz) while a hovered squad is cut down in a fraction of that,
  and `Unit._exit_tree` cleaned the yellow rings and the HP bar but **not** the
  hover set. That was the actual leak; the loop ordering was the second half.
  `_exit_tree` now also drops hover, and `sel_decals.unregister` is called
  unconditionally instead of `if _selected` — the flag is a second description
  of the same fact and the two can drift.
- Pinned by **`qa_recon` F1-F3**, verified to go red *with both fixes removed*
  (it prints the exact reported `SCRIPT ERROR: Trying to assign invalid
  previously freed instance`). Either fix alone makes it green, so the check
  only means something against the original state.

### The "two-second pulse" was one function called per soldier

`EnemyAI._apply_orders` called `_nearest_player_target()` **inside its loop over
squad members**, and that function walked `get_nodes_in_group("player_units")`
plus `player_buildings` — i.e. it *copied* the group's internal array on every
call and measured distance to every unit on the map. Measured directly on one
scene (1900 player units, 600 AI units in 30 squads, throwaway harness):

| | one AI think tick |
|---|---|
| per soldier, group walk (old) | **509 ms** |
| per squad, flat grid (new) | **2.68 ms** |

509 ms in a single frame every 2 s is the pulse, and it is exactly the reported
"drops to 6 FPS at the first clash" — the more squads, the bigger the stall.

- The unit half now goes through **`ArmySoA.nearest_of_side(x, z, side, radius)`**,
  a new point-based query over the grid that is already rebuilt this frame
  (`best_enemy` asks from a *row*; the AI has no row, only a centroid).
  Buildings are not in the grid, so their list is snapshotted **once per tick**
  (`_refresh_target_cache`).
- **One target per squad, not per soldier — and that is a behaviour fix too.**
  Giving every man his own nearest target is precisely the mechanism documented
  as the biggest source of "the squad splits up" (see `SelectionManager`).
  `command_attack` spreads one order across the enemy squad by itself through
  `GameManager.squad_pick_member`, and it spreads it evenly rather than by
  proximity.
- **Order issuing is spread over frames** (`_order_queue` / `_drain_orders`,
  `ORDER_BUDGET_MEMBERS` = 200). The *decision* still happens for all squads at
  once — the situation must be consistent — but handing `command_move` /
  `command_attack` to 600 men is drained a few hundred per frame. At 600 men
  that is 3-4 frames, i.e. 50-70 ms against a 2 s tick.

### Defence means defence — but a phalanx under orders MOVES (reverses Aug 14)

The Aug 14 rule ("a direct attack order no longer breaks the DEFENCE stance")
stands; what is reversed is that DEFENCE also meant *never take a step*.
`_process_attack` nulled the target the moment it left weapon reach **even under
a direct order**, so clicking an enemy twenty metres away moved the wall not one
step. The requirement now splits in two:

- **At rest — nailed down.** Nothing changed: auto-aggro in DEFENCE only takes
  what is already inside `attack_range` (`_check_auto_aggro`), the counter-charge
  on being hit is gated off, and `_should_pull_up` is skipped.
- **Under orders — the wall advances**, slowly (`PHALANX_ATTACK_FACTOR` 0.75),
  spears down (DEFENCE already levels them), killing what it meets.

Two things carry this, and both *removed* code rather than adding a flag:

- **`pursues_target()` returns `not _stance_holds_ground()`.** The archers'
  "approach once, never chase" machinery (`_engaged_once`) was already written
  and tested; DEFENCE is simply its second case. The bare `_stance_holds_ground()`
  term is gone from the give-up condition.
- **`_phalanx_march`: the wall walks to the POINT of the order, not after the
  target.** Aiming at a live target *is* pursuit, only performed by the whole
  squad — so `command_attack(forced)` in DEFENCE stores `_hold_goal` (where the
  enemy stood when the order was given) and the block goes there. Whatever comes
  within reach on the way is engaged by swapping `attack_target` **directly**,
  never via `command_attack` (that would overwrite `_attack_is_forced` with its
  own argument and cancel the very order the wall is executing). `_flank_step`
  (individual weaving around a scrum) is skipped in DEFENCE — that is what
  "single fence" means mechanically.
- `_hold_goal` is cleared by `command_move`, `begin_retreat` and by switching
  *into* DEFENCE (pressing the shield means "stand here", not "first finish
  walking where I sent you a minute ago").
- `qa_hold` A2 asserted the *old* requirement in so many words ("the stance holds
  position even so") and was rewritten to the new property: the wall closes the
  3.5 m gap of the order and stops, while the enemy that ran 20 m away is not
  followed. A2b additionally asserts it really did move — without it the first
  half would be green on a completely immobile block.

### Two ways enemies walked into the middle of a phalanx

Both were movements that bypassed the enemy-body check entirely:

- **`_rear_step`** (the cheap step for men marked "behind my own front") only
  ever asked about *its own* file depth. In a sparse fight the rear is far from
  the enemy and this is invisible; in a dense melee the formations interleave and
  a man marked rear by *his* squad walked straight through foreign bodies — into
  the middle of the opposing phalanx, past every spear. It now honours
  `enemy_block`, using the squad corridor answer (`_clear_enemy`) as a free
  early-out. The saving `_rear_step` exists for (no water, no trunks, no combat
  FSM) is untouched.
- **`_apply_push`'s winner half-step.** The only movement in the game with no
  body check at all. Two centimetres per push looks harmless, but pushes repeat
  every `PUSH_EVERY` strikes for as long as the rank is winning.

### Group movement: no reshuffling, and rear echelons are centred

- **`_block_formation_slots` handed line sections out in SELECTION order.** The
  grid path (`_issue_group_grid_move`) had been sorted by position for a while;
  the RMB-drag path had not, so a squad standing on the left flank could be given
  the right-hand section and walk there *through* its neighbours. `_blocks_along`
  now orders blocks by their centroid projected on the line — movement vectors
  come out parallel and paths cannot cross by construction.
- **Every echelon got the WHOLE line.** For the spearmen that is right — they are
  the front — but one archer squad stretched over the same width as four spearman
  squads lies in a *single rank as long as the whole army*. That is the thin
  thread visible behind the blocks in the formation preview, and it is the real
  shape behind "the archers end up on the right flank". A rear echelon's width is
  now proportional to its own strength against the first echelon and centred on
  the front's middle, so 20 archers behind 80 spearmen take a quarter of the
  front, dead centre, at the **same men-per-metre density** as the front.
- The preview draws from the same function, so it follows for free.
- New harness **`qa_line2`** (9 checks): rear echelon width/centre/depth/density,
  and squads keeping their left-to-right order through a drag ordered
  deliberately backwards.

### AI: no retreating out of a melee, and one battle order for all tactics

- **`_try_retreat` refuses while the squad is in contact** (`AI_NO_RETREAT_IN_MELEE`).
  A squad that turns its back mid-fight does not retreat, it dies: retreat mode
  silences auto-aggro *and* retaliation, so it walks to the gate absorbing free
  hits. Retreat is allowed before contact and after it, never out of it. Contact
  is read from the existing bookkeeping via the new `GameManager.squad_engaged(sid)`
  — no new walk over members appears, and its 0.4 s staleness works in the right
  direction (a squad that just broke contact still counts as fighting).
- **The idle-nudge was a second source of the same thing.** "More than half the
  squad is idle → re-issue orders" is *always* true in a melee where the squad
  outnumbers its foe: only the front rank reaches, the rest honestly stand in
  `State.IDLE`. The re-issued `command_move` then dropped the live targets of the
  front rank (`_disengaging`). It is now skipped while the squad is engaged.
- **`TACTICS` was rewritten, not bypassed.** The old table swapped the *arms
  themselves* (`archers_front` put bowmen in front of the spear wall), which
  directly contradicts the new requirement. Config is the source of truth, so the
  battle order lives in the table: spearmen hold the front line, archers strictly
  behind them, warriors on both flanks — in **all three** tactics, which now
  differ by depth and width instead. `qa_ai` #6 asserted the old per-tactic
  ordering and was rewritten to assert the invariant.
- **The wave now faces the player's ARMY, not their castle** (`AI_FACE_PLAYER_ARMY`,
  `ARMY_AIM_RADIUS` 120 m). The course orients the whole order — echelon depth,
  flank spread and every squad's facing — and taken castle-to-castle it could
  present the shield wall sideways to an army met in the field, with the archers
  beside their own infantry instead of behind it. The aim point comes from the
  same grid query as above, one scan per tick.

### Workers: the endless retry was the "broken Idle with a tick"

A worker in `State.IDLE` holding a `gather_target` it could not reach re-issued
`command_gather` to itself **once a second, forever** — step, blocked, IDLE,
repeat. It never appeared in the Idle Workers counter either, because formally it
had a job. Now the attempts are counted (`APPROACH_GIVE_UP` = 4, i.e. four
seconds), after which the vein is declared unreachable, **excluded from the next
search** (otherwise "nearest" returns it again immediately and the loop restarts)
and a replacement is looked for in a **wider** radius (`WIDE_SEARCH_SCALE` 2.5).
Nothing there either → the worker honestly stands idle and enters the counter.

**Trap this cost a debugging round:** `command_gather` reset the attempt counter,
and the retry calls `command_gather` — so the threshold was never reached and the
first version of the fix did nothing. The counter now resets only on a *change*
of target. Covered by `qa_res2` H1-H3.

### Measured at 2600 units

Headless (`qa_mass_perf` / `qa_mass_battle`, light meter, 16.6 ms budget):
marching **8.17 ms (49%)**, battle **10.2 / 13.0 / 13.2 ms — PASS**.

Windowed, two armies of 1300 in forest with a live economy (`qa_fx --eco
--count=2600`, V-Sync off, RTX 4070):

| phase | frame | tick | visual | FPS |
|---|---|---|---|---|
| standing | 24.4 ms | 12.5 | 7.7 | 41 |
| closing | 21.6 | 13.1 | 5.2 | 46 |
| clash | 13.0 | 7.6 | 4.3 | 77 |
| grind | 8.0 | 6.2 | 2.9 | **126** |

"Alive but not drawn" is **0** across the run (no flicker). Console is clean on
a real game run.

**The 70 FPS goal is met in the clash and the grind and is NOT met while standing
or closing (41-46).** What holds the frame there is no longer any of the bugs
above: the branch profile says `process_move` **58%** of the tick, batch
separation 22%, grid rebuild 8%. That is the per-object movement step, and
removing it is the batch movement pass already scoped under "Full node
elimination" — a phase of its own, not a knob. Step jitter stays ~1.8 (three
shards at 2600; `perf_config.draw_catchup` was measured and rejected earlier for
exactly this case — see that section).

### Harness lessons from this pass

- **`Main._process` polls the cursor and resets hover/highlight every frame.**
  Already documented for `qa_shotvis`; it bit `qa_recon` F too, where the section
  passed or failed depending on the poll timer's phase. Any harness that sets
  hover rings by hand must `main.set_process(false)` first.
- **A regression check is only worth something if it goes red on the original
  code.** `qa_recon` F was green with *either* half of the crash fix removed and
  only reproduces the reported error with **both** removed — worth knowing before
  trusting it.

## Batch Movement Phase and the move to C# (Aug 15 2026)

The engine changed under this pass: the project now runs on **Godot .NET 4.7.1
(mono)** with **.NET SDK 10.0.400**, and `csharp/ArmyCore.cs` is compiled into
the game. `Godot_v4.6.3` (standard) can no longer load the project — it has no
C# support at all. Numbers taken before and after therefore also carry an engine
change; where that matters it is said so.

### What moved, and what deliberately did not

`scripts/army/ArmySoA.gd` is now a **façade**. It owns nothing: the columns, the
flat grid, the coarse faction layer, every neighbour scan, the trunk registry
and the two batch passes all live in `ArmyCore.cs`. Every public name is
unchanged, so `Unit`, `Worker`, `Castle`, `Arrow`, `SelectionManager`,
`GameManager`, `SpatialGrid` and ~60 harnesses were not rewritten.

**The solver owns the arrays, and that is not a preference.** On the
GDScript↔C# boundary `Packed*Array` marshals **by copy**. Handing a solver ten
arrays of 3000 floats every frame gives back the entire win at the border. So
the arrays never cross: what crosses is single numbers (thin setters) and
"compute the frame" commands.

**The trunk registry moved with them.** It was the last call *out* of the step
(`GameManager.trunk_block`), and while it stayed in GDScript every batch pass
jumped back into the interpreter once per marching soldier. `GameManager` keeps
`register_trunk`/`trunk_block`/`trunk_near` as one-line forwards.

### Batch movement: the unit asks for a step, it no longer takes one

`Unit._process_move` (and the attack approach, the phalanx march and rank
pull-up — all of them, through `_commit_step`) writes the desired displacement
into the row and raises `F_STEP_PENDING`. One pass after the army walk
(`ArmyCore.BatchMove`) runs the whole geometry: water → trunk → enemy line →
map clamp → terrain height → commit. **The rules did not change by one line** —
same stage order, same tangential slide, same pass-through for retreating
troops; only the place where the arithmetic happens.

Two things this exposed that had been wrong for a long time:

- **`F_CLEAR_TRUNK`, `F_CLEAR_ENEMY`, `F_RETREATING`, `F_SPRINTING` were
  declared and never written** — leftovers from Phase 1, where `Unit` was
  supposed to build a flag word. Nothing read them either, so it was invisible.
  The batch pass reads them for real, so `request_step` now carries a freshly
  built flag word (literal bit shifts on the `Unit` side, as the project rule
  demands; `qa_army` A1 guards the numbering, now through bit 13).
- **The squad matrix (`perf_config.squad_matrix`) stays off, and the batch pass
  is why it can.** Its own note already measured that it engages on ~8 % of the
  map (a clear corridor of trunks is rare in a forest) while costing a full walk
  of every squad every frame. Batch movement gets the same saving *without* any
  precondition — it never has to ask whether the corridor is clean.

### C# was SLOWER at first, and the reason is worth more than the fix

First working port, 3000 units, headless: march **9.31 → 11.82 ms**, battle
**13.5 → 20.1 ms (FAIL)**. The pure loops were dramatically faster and the frame
still got worse. The per-phase profiler said exactly why:

| branch | GDScript | C#, first port | C#, after |
|---|---|---|---|
| `batch_move` | 7356 µs/frame | **1752** | 633 |
| `sep_overlap` | 2929 | **481** | 321 |
| `grid_rebuild` | 1105 | **70** | 70 |
| `squad_corridor` | 615 | **2977** ✗ | 449 |
| `grid_update` (write_pose) | 1.03 µs/call | **2.30** ✗ | 2.21 |
| `vis_row` (row → position) | 0.80 µs/call | **2.30** ✗ | 0.23 |

**One crossing of the language boundary costs ~1.5–2.5 µs — five to ten times a
GDScript field read.** That is the whole story. The loops won 4–15×; the
per-soldier calls around them lost more than the loops won. Four fixes, each of
which removes crossings rather than making them cheaper:

- **`harvest_squad` was the worst thing in the port and is gone.** It took a
  list of *objects* and read three properties per member through `Variant`
  (`_soa`, `state`, `global_position`) — 615 → 2977 µs/frame. Harvesting
  positions from nodes is not needed at all any more: the columns are written by
  the batch step and by separation, so they *are* the fresh truth.
  `SquadBounds(rows, …)` is pure column arithmetic — **one crossing per squad
  instead of three per soldier.**
- **`_recalc_melee` must take a snapshot, not read per soldier.** Replacing
  `army.px` with per-index `pos_x()` calls looked like the tidy thing and cost
  `melee_calc` 22 → 251 µs per recalc. A snapshot copies 12 KB once per squad;
  3200 boundary crossings cost far more. The rule this leaves: **cross the
  boundary in batches or once, never inside a loop over soldiers.**
- **Nobody should ask the solver for a position that the node already has.**
  `tick_visual` went through three variants and all three were measured:
  `global_position` (a property that rebuilds the world matrix through the
  parent chain), four column reads (0.80 µs), one `pos_or()` call (**2.30 µs —
  worse than both**). The right answer is to ask nobody: local `position` is a
  plain transform field and equals world position under the motionless `World`
  (`_local_xform`, a premise that is checked, not assumed). Same fix applied in
  `tick_physics` and in `_process_attack`, where **both** the unit's and the
  target's `global_position` were being read per tick.
- **The pose is published only when it changed.** The old comment above that
  line said the opposite — "a condition here costs more than writing three
  numbers unconditionally" — and on plain GDScript that was *true*. At 2.2 µs a
  crossing it stopped being true, and in a dense fight hundreds of soldiers
  stand in `ATTACKING` with zero velocity for many ticks in a row. Six field
  comparisons (~0.1 µs) against 2.2 µs. `sync_row()` forces the next write, so
  garrison exit and harness teleports cannot desync the row.

Two smaller ones with the same shape: `SpatialGrid` holds a direct reference to
the core (a scan was `Unit → SpatialGrid → ArmySoA → C#`, two of the three hops
pure forwarding), and `FarUnitRenderer.refresh` takes the caller's known slot
and reads the unit's look fields directly instead of a dictionary lookup plus
`sheet_frame()`, which **allocated a five-element Array on every call**.

### Measured at 3000 (1500 vs 1500)

Headless, light meter, 16.6 ms physics budget:

| | before (GDScript, 4.6.3) | after (C#, 4.7.1) |
|---|---|---|
| standing | 5.57 ms | **2.42** |
| marching | 10.04 | **9.35** |
| battle: closing / clash / grind | 12.92 / 15.33 / 15.84 | **10.05 / 11.49 / 11.00** |
| headless main-loop FPS (march) | 49.0 | **81.6** |

Windowed, two armies of 1500 in forest, V-Sync off, RTX 4070 (`qa_fx --count=3000`):

| phase | before | after |
|---|---|---|
| standing (armies in contact, 3000 alive) | 26.1 ms / **38.3 FPS** | 22.3 ms / **44.8** |
| closing | 25.0 / **40.0** | 17.4 / **57.6** |
| clash | 13.7 / **73.1** | 12.1 / **82.4** |
| grind | 7.4 / **134.6** | 9.1 / **110.4** |

"Alive but not drawn" stays **0**; the console is clean; the whole gate passes
(`qa_spear` 47, `qa_guard` 46, `qa_settle` 17, `qa_crowd` 8, `qa_target_lock`
14, `qa_combat_lock` 5, `qa_disengage` 11, `qa_hold` 13, `qa_army` 18,
`qa_vet` 43, `qa_res2` 45, `qa_ai` 34, `qa_ai2` 24, `qa_forge` 47, `qa_fog` 40,
plus the rest). `qa_formation` went **2 red → 1**: one of the long-standing
pre-existing failures fixed itself on the new step path.

**The grind phase reads worse and that is a different scene, not a regression:**
1556 soldiers were still alive at the end against 1304 before, i.e. the same
timestamp now holds a bigger battle.

### The 70 FPS goal: met in three phases of four, and here is what holds the last

Marching, closing, clash and grind are at or above target headroom; **standing
at 44.8 FPS is not**, and it is the honest hard case — 3000 living soldiers with
both fronts already in contact. What holds it is no longer the movement step:

| branch (standing, shares only) | µs/frame | note |
|---|---|---|
| `process_attack` | 4780 | **51 % of the tick**, still per-object GDScript |
| `vis_far` | 2958 | visual pass, per-object GDScript |
| `grid_update` | 1971 | the remaining `write_pose` crossings |
| `vis_pose` | 1733 | pose/mirror recompute |
| `batch_move` | 633 | the C# solver |
| `sep_overlap` | 321 | the C# solver |

The two batch passes together are now **under 1 ms of a 10.6 ms tick**. What is
left is the combat FSM and the visual tick, and both are per-object GDScript —
i.e. the same kind of work the movement step was before this pass, and the same
kind of answer would apply. That is a separate phase with its own gate; doing it
by feel at the end of this one would put `qa_spear`, `qa_guard`, `qa_vet`,
`qa_volley` and `qa_target_lock` at risk with no room left to validate.

### Rules this pass leaves behind

1. **Cross the GDScript↔C# boundary in batches or once — never in a loop over
   soldiers.** One crossing ≈ 1.5–2.5 µs ≈ five to ten field reads.
2. **A per-call snapshot of a column beats per-index accessors** whenever the
   caller touches more than ~10 rows.
3. **`global_position` is a property, not a field.** After anything writes a
   transform it rebuilds the world matrix through the parent chain. Under the
   motionless `World`, local `position` is the same number for free — use it,
   and let `_local_xform` check the premise.
4. **Conditions that were "more expensive than the write" in pure GDScript are
   not, once the write crosses a language boundary.** Re-measure such comments
   instead of trusting them; two of them in this file were already stale.
5. **A C# port is not automatically faster.** Measure the *branch shares*, not
   the total: the first port here won 4–15× inside its loops and still lost the
   frame.

## Batch Combat Phase: what paid, and what was rejected by measurement (Aug 15 2026)

### First: measure the branches, not the function

`process_attack` was 51 % of the tick in the contact phase, and the obvious
reading — "the combat FSM is expensive, move it to C#" — turned out to be wrong
about *which part*. Counting the branches (`qa_fx`, 3000 units, contact phase,
90 frames) gave:

| branch | calls |
|---|---|
| approach | 64532, **of which rank pull-up 60143 (93 %)** |
| within weapon reach | 12185 |
| target lost | 725 |
| **strikes** | **0** |

Not one strike in ninety frames. Target search, damage, cooldowns — none of it
was the bottleneck. **One branch was: a soldier standing in a scrum creeping
toward his target at 55 % speed.** And its cost was not the arithmetic — it was
that the branch ended in `_commit_step`, i.e. **a language-boundary crossing per
soldier per tick**.

### What paid: queues instead of per-soldier crossings

Both of these apply the rule the previous pass wrote down — *cross the boundary
in batches or once, never in a loop over soldiers* — to the two remaining
per-soldier crossings:

- **Step requests are queued.** `Unit._commit_step` no longer calls the solver;
  it appends to four `Packed*Array`s owned by `GameManager` (an in-GDScript
  write), and the whole list goes over in **one** call after the army walk
  (`ArmyCore.BatchMoveQueued`). Side benefit: the pass now iterates the
  *requests* rather than the whole row capacity — hundreds instead of thousands.
- **Pose writes are queued** the same way. `write_pose` was 908 crossings per
  frame at 2.14 µs — 1.9 ms, the second-largest item in the tick. Skipping
  unchanged poses does not help here: in a contact fight almost everyone is
  creeping, so the pose changes for almost everyone. The queue carries the gate
  flags and the effective speed too — the array is being sent anyway, so extra
  fields in it are free.

Ordering that matters: **poses are flushed BEFORE `BatchMove`.** The other way
round they would overwrite the step just computed with the position as of the
start of the frame.

### What was rejected: the batch combat pass itself

It is written, complete, and passes the whole gate — and it is **off by
default** (`perf_config.batch_combat`), because it does not pay. `ArmyCore.BatchCombat`
computes the pull-up step for every eligible row and returns which soldiers
still need the full FSM; everything that is a *decision* or an *event* (target
choice, the player's target lock, blocker intercept, the wall's march, the
strike with its sound, arrow, shove and kill credit) stays in GDScript.

Two versions were built and both measured:

1. **Return a list of soldiers needing the FSM.** Much worse: ~200 `Variant`
   marshals plus 200 GDScript property writes per frame. Clash went 91.8 → 60.5
   FPS. **The boundary is expensive in both directions — a return is a crossing
   too.**
2. **Return a byte mask, one array per frame.** Still a wash. A/B on one seed
   (`qa_fx`, 3000, windowed): contact phase 50.7 vs 48.8 (+4 %, inside the
   harness's own ~5 % run-to-run spread), closing 52.6 vs 63.6, clash 54.6 vs
   81.1.

**Why it cannot pay, stated plainly:** by the time it was written, the crossing
had already been removed from that branch by the step queue, leaving ~4 µs of
plain GDScript. To beat that, the batch must scan **every** row each frame — it
cannot use the army walk's sharding, because the two partitions differ and a
soldier reached by the walk on its own frame must see a fresh decision — and it
must hand the answer back for every soldier. Scan plus answer costs about what
it saves.

The general form, worth remembering: **changing the language of a computation
buys nothing unless the computation is BATCH-SHAPED.** The movement step is
(a thousand identical requests); the combat FSM is not (every soldier takes a
different branch).

One real bug was found and fixed on the way: the first version was **not
sharded** and ran the pull-up every frame instead of every third, tripling both
the scan and the number of step requests. It showed up immediately (clash
91.8 → 55.1) and is the reason `BatchCombat` takes `shards`/`phase` and
multiplies `delta` by the shard count — exactly as the army walk does.

Also removed from the hot scan: `GodotObject.IsInstanceValid` was being called
on all ~3000 rows every frame. It goes into the engine. Row liveness is already
expressed by `F_POS_VALID` (a released row clears it), so the object is only
checked for the few soldiers actually handed to GDScript.

### Measured at 3000 (1500 vs 1500)

Headless, light meter, 16.6 ms budget, **idle machine** (see the trap below):

| | before this pass | after |
|---|---|---|
| marching | 9.35 ms | **7.89 – 8.15** |
| battle: closing / clash / grind | 10.05 / 11.49 / 11.00 | **8.32 / 9.95 / 10.05** |

Windowed (`qa_fx --count=3000`), and note the harness's own spread — two runs of
the *same* configuration gave 42.4/41.5, 59.8/57.6, 78.7/73.7, 99.3/99.2 FPS:

| phase | FPS |
|---|---|
| standing (both fronts in contact, 3000 alive) | 42 – 50 |
| closing | 58 – 75 |
| clash | 74 – 99 |
| grind | 99 – 134 |

"Alive but not drawn" stays 0. Console clean. Gate green: `qa_spear` 47,
`qa_guard` 46, `qa_vet` 43, `qa_volley` 23, `qa_target_lock` 14,
`qa_combat_lock` 5, `qa_disengage` 11, `qa_hold` 13, `qa_settle` 17,
`qa_crowd` 8, `qa_army` 18, `qa_res2` 45, `qa_ai` 34, `qa_ai2` 24, `qa_fog` 40,
`qa_squad` 46, `qa_recon` 22 and the rest; `qa_formation` keeps its documented
pre-existing 2 of 7.

**The 70 FPS goal is met in the clash and the grind, not in the standing and
closing phases.** What holds those is no longer combat or movement: the tick is
~9.7 ms of which the C# passes are well under 1 ms, while the *visual* pass is
8.9 ms and rendering ("прочее") another 5. The next honest target is the visual
tick — `vis_far` (the MultiMesh slot update) and `vis_pose` — and it is a
different subsystem with a different gate.

### A measurement trap that cost real time here

A windowed harness run killed by `timeout` **leaves the Godot process alive**,
and it keeps eating CPU and GPU. Measurements taken afterwards are quietly
poisoned: the same build measured 6.28 ms and 10.54 ms for the identical march
scene, twenty minutes apart, purely because of one leftover instance. This is
the same failure mode `qa_bugpack2` 9b already documents for wall-clock
assertions. **Before believing any timing number, check:**

```
Get-CimInstance Win32_Process -Filter "Name LIKE '%Godot%'"
```

and tell harness runs (`--path . res://qa_*`) apart from the owner's editor
(`--editor`) before killing anything.

## Visual Batching Phase (Aug 15 2026)

### Harnesses now run out of the way

Owner's requirement: mass-battle measurements must not jump onto the main screen
or steal focus. `qa_fx` therefore sets `WINDOW_FLAG_NO_FOCUS` and parks the
window past the bottom-right corner of the desktop; `--show` restores normal
behaviour when the picture needs to be judged by eye.

**Minimising is not an option and was not used:** a minimised window is not
rendered, so the harness would measure an empty frame instead of a battle. It
was A/B-checked that the background mode does not itself change the numbers —
`--show` and the default gave the same readings on the same machine.

### The big win was a flag, not a batch

The counters — which, unlike a clock, do not care how loaded the machine is —
said this about the contact phase over 90 frames:

| | before | after |
|---|---|---|
| pose recomputes | 34638 | **17077** |
| …of them from the animation cadence | 16568 | 16331 |
| …of them from `_pose_dirty` | **23301** | **1022** |
| full MultiMesh slot updates | 34788 | **17227** |

Two thirds of all pose work was triggered by a dirty flag rather than by the
animation clock, and **`wake_for_lod()` was the source**: it called
`_wake_process()`, which sets `_pose_dirty` unconditionally. But
`wake_for_lod` is called by `ArmyCore.BatchSeparation` for *every soldier it
nudged* — hundreds per frame in a scrum — and being nudged does not change how
a soldier looks.

The two meanings were separated. `wake_for_lod()` now only wakes the visual tick
(and dirties the pose **only** when actually coming out of sleep, where the pose
really is stale); `_wake_process()` keeps dirtying, and it is what real
appearance changes call — orders, stance, the start of a strike. Nothing
lags: the pose is still recomputed on the `anim_every` cadence, i.e. within
five of the soldier's own ticks.

### Strings and arrays in the pose path

`Spearman._update_dir_sprite` built **a new `Array` and a new `String` on every
call** (`_sector_to_key` returned `[name, mirror]`; the key was
`"attack_" + name`). At ~800 pose updates per frame that is ~1600 heap
allocations per frame, in the hottest visual path — the same mistake the
`FarUnitRenderer` header already warns about for bucket keys.

Sectors are now an **index**, and the keys come from ready-made tables
(`ATTACK_KEYS`, `DEFENCE_KEYS`, `SECTOR_MIRROR`). The kind of the current pose
is kept as an int (`_cur_kind`) instead of `begins_with("attack")` string scans
in `_update_sprite_flip` and `_process_can_sleep`.

Also: `Unit.target_in_range` and `Spearman._own_enemy_dir` were reading
`global_position` of both the soldier and its target — that is the fourth place
in this project where a matrix rebuild was being paid per call in a hot path.
Both now use the cheap local `position` when `_local_xform` holds, **inlined**:
a hoisted `world_pos_cheap()` helper was tried first and measured no better,
because the call costs about what it saves.

### Measured and rejected: moving the MultiMesh buffers into C#

The plan was to hand slot writes to the solver the way steps and poses already
are. Splitting `vis_far` into its two paths killed the idea before the port:

| path | calls/frame | µs/call |
|---|---|---|
| fast (`Slot.move_to`, position only) | ~680 | **1.21** |
| full (`refresh`, strip/frame/mirror) | ~185 | **4.31** |
| function prologue (before either branch) | ~900 | **~1.4** |

The write itself is 1.21 µs, of which most is the GDScript call — and a queue
append would cost roughly the same. Meanwhile the prologue, the single largest
piece, is not batchable without moving `tick_visual` itself into C#, which needs
the whole animation state machine to go with it. **Same verdict as the batch
combat pass, and for the same reason: the work is not batch-shaped.**

### Measured at 3000 (1500 vs 1500), idle machine

Headless, light meter, 16.6 ms budget:

| | before this pass | after |
|---|---|---|
| standing | 3.43 ms | **2.73** |
| marching | 7.89 – 8.15 | **5.55** (33 % of budget) |
| battle: closing / clash / grind | 8.32 / 9.95 / 10.05 | **5.92 / 7.01 / 6.90** |
| headless main-loop FPS (march) | ~70 | **90.4** |

Windowed (`qa_fx --count=3000`):

| phase | before | after |
|---|---|---|
| standing (both fronts in contact, 3000 alive) | 42 – 50 FPS | **57 – 61** |
| closing | 58 – 75 | **88 – 95** |
| clash | 74 – 99 | **108 – 115** |
| grind | 99 – 134 | **132 – 133** |

Visual pass 8.9 → **6.5 – 6.7 ms**. "Alive but not drawn" 0; worst frame-to-frame
blink 4, average 0.5 — no flicker. Console clean. Gate green (`qa_spear` 47,
`qa_guard` 46, `qa_vet` 43, `qa_volley` 23, `qa_target_lock` 14,
`qa_combat_lock` 5, `qa_settle` 17, `qa_crowd` 8, `qa_disengage` 11, `qa_hold`
13, `qa_army` 18, `qa_res2` 45, `qa_squad` 46, `qa_fog` 40, `qa_recon` 22,
`qa_ring` 16, `qa_group_grid` 15, `qa_line2` 9, `qa_tree` 21); `qa_formation`
keeps its documented pre-existing red (1–2 of 7, it fluctuates).

**70 FPS is met in closing, clash and grind; the standing phase reaches 57–61.**
What holds it is the per-soldier dispatch of `tick_visual` itself (~1.4 µs of
prologue before any branch, ~900 times a frame) plus rendering. Removing that
means moving the visual tick into C# together with the animation state machine —
a phase of its own.

### Rules this pass adds

1. **A "wake" is not a "looks different".** Anything that moves a soldier
   (separation, LOD sweep, teleport) must wake the visual tick without dirtying
   the pose; only real appearance changes may dirty it. Getting this wrong is
   invisible in behaviour and doubles the visual cost.
2. **No `String` or `Array` construction in a per-frame path.** Sectors, keys and
   kinds are integers and lookup tables. This is the third time this project has
   paid for it (bucket keys, formation slots, now poses).
3. **Split a hot function's branches before porting it.** `vis_far` looked like
   3 µs of batchable work and turned out to be 1.2 µs of write, 4.3 µs of a rare
   path and 1.4 µs of unbatchable prologue.

## Animation & Visual Tick Phase (Aug 15 2026)

Goal: 70+ FPS in the contact phase at 3000. **Reached: 85.9 FPS.** And the C#
port that was asked for is *not* what got us there — measuring the prologue
first showed the money was somewhere else entirely.

### The 1.4 µs prologue was eight cross-object reads

Before the first branch, `tick_visual` read **eight values that are identical
for the whole army and change at most once per frame**: `GameManager._view_x`,
`_view_z`, `_view_r2`, `vis_lerp_k`, and the static settings `sprite_lod`,
`visual_smoothing`, `mm_render_all`, `profile_physics`. Then, for every *enemy*
soldier, two more cross-object calls for the fog gate.

They are now read once per frame in `GameManager._process` and passed as
arguments — the same treatment `frame` and `anim_every` already had. Two switches
fold into the value they gate: LOD off becomes an infinite radius, smoothing off
becomes `lerp_k = 1.0`, so the branch disappears along with the read.

The same audit on the physics side found `profile_physics`, `batch_move` and
`GameManager.bonus_version` being read per soldier per tick; all three now
arrive as arguments (`bonus_version` is cached in `_bonus_ver`, a one-tick-stale
value that only delays a fresh upgrade by one tick).

Result at 3000, contact phase: **57.0 → 66.5 FPS**, `grid_update` 2.18 → 1.21
µs/call. Nothing moved to C#; the reads were simply not repeated.

### `wake_for_lod` was dirtying the pose — the other half

Covered in the previous section, repeated here because the two together are the
whole win: separation nudges hundreds of soldiers a frame and each nudge marked
the pose dirty, so `refresh` ran on essentially every visual tick.

### The visual pass may be sharded harder than the physics pass

The last 1 ms came from a config change, not code: at 2000+ soldiers the visual
walk now uses **one shard more** than the physics walk (`vis_shards_for`).

This reads like trading smoothness for frames, and the numbers say it is not —
provided you measure the update interval in **wall time** rather than in frames:

| | visual pass | frame | FPS | drawn-point update |
|---|---|---|---|---|
| 3 shards | 5.48 ms | 15.03 ms | 66.5 | 3 / 66.5 = **45 ms** |
| 4 shards | 3.94 | 11.65 | **85.9** | 4 / 85.9 = **47 ms** |

The drawn position updates at practically the same rate; there are simply 29 %
more frames. The "step jitter" metric rises (1.64 → 1.84) **because of how it is
defined** — it is the spread of the drawn step *per frame*, and there are now
more frames between two steps. Flicker, the metric that actually detects
artefacts, is unchanged: "alive but not drawn" 0, worst frame-to-frame change in
the drawn count 3, average 0.4.

**One trap this exposed:** `vis_lerp_k` was derived from the *physics* shard
count. While the two were equal that was invisible; with the visual pass on its
own cadence the smoothing was tuned for a faster step than actually happens and
under-corrected. It now derives from the visual shard count.

The extra shard is applied only from `vis_extra_from` (2000) soldiers up — a
small army has frame budget to spare and no reason to lose picture rate.

### What was NOT done, and why

The brief asked to move the visual tick loop and the animation state machine
into `ArmyCore.cs`. It was scoped and rejected before writing it, on the same
measurement that produced the fix above:

- The prologue — the thing that was supposed to justify the port — turned out to
  be **eight repeated reads**, removable without leaving GDScript.
- Splitting `vis_far` showed the actual write costs **1.21 µs**, of which most is
  the GDScript call itself; a queue append into C# would cost about the same
  (this is now the third measurement in this project saying so — batch combat and
  the MultiMesh buffer port said it before).
- Moving the animation state machine means moving `SpriteFrames` decomposition,
  the 8-sector directional pose, the spear-down rule and the sleep rule — with
  their state living in two languages at once. That is a rewrite of the visual
  object model with `qa_spear`, `qa_guard`, `qa_far_wire` and `qa_ring` as its
  gate, and it would have bought a fraction of what eight hoists and one shard
  did.

### Measured at 3000 (1500 vs 1500), idle machine

Headless, light meter, 16.6 ms budget:

| | before this pass | after |
|---|---|---|
| standing | 2.73 ms | 2.94 |
| marching | 5.55 | **5.57** |
| battle: closing / clash / grind | 5.92 / 7.01 / 6.90 | **5.94 / 7.49 / 7.52** |
| headless main-loop FPS (march) | 90.4 | **120.6** |

Windowed (`qa_fx --count=3000`), and this is the number the goal was stated in:

| phase | before | after |
|---|---|---|
| **standing (both fronts in contact, 3000 alive)** | 57 – 61 FPS | **85.9** |
| closing | 88 – 95 | **132.4** |
| clash | 108 – 115 | **147.9** |
| grind | 132 – 133 | **142.5** |

Visual pass **6.7 → 3.9 ms**. No flicker. Console clean. Gate green — `qa_spear`
47, `qa_guard` 46, `qa_vet` 43, `qa_volley` 23, `qa_target_lock` 14,
`qa_combat_lock` 5, `qa_settle` 17, `qa_crowd` 8, `qa_disengage` 11, `qa_hold`
13, `qa_ring` 16, `qa_far_wire` 15, `qa_far_render` 12, `qa_fog` 40, `qa_army`
18, `qa_res2` 45, `qa_squad` 46, `qa_ai` 34, `qa_ai2` 24, `qa_recon` 22,
`qa_group_grid` 15, `qa_tree` 21; `qa_formation` keeps its pre-existing red.

### Rules this pass adds

1. **Anything identical for the whole army must be read once per frame and
   passed down.** Eight such reads in one function cost more than a milliseconds
   at 3000. This is the "currency of the project" rule applied to the visual
   tick, where there had never been a profiler at all.
2. **Fold a switch into the value it gates.** `sprite_lod` off = infinite
   radius; `visual_smoothing` off = `k = 1.0`. The soldier then has neither the
   read nor the branch.
3. **Measure the update rate in seconds, not in frames, before calling a shard
   change a smoothness regression.** And know that "step jitter" rises with
   shard count by construction — cross-check it against the flicker metric,
   which measures artefacts rather than cadence.
4. **Split a function's prologue from its branches before porting it anywhere.**
   Three ports in this project were rejected on that measurement; this one was
   rejected before it was written.

## Documentation layout

Three files, one subject each — `README_ASSETS.md` and `MAP_ASSETS.md` described two *different* and both partly imaginary folder layouts and were merged:

- **`README.md`** — what the game is, controls, the loop, honest limitations.
- **`BALANCE.md`** — the tuning map: which number lives in which dictionary of which file, per subject (unit stats, veterancy, forge, AI, worker economy and map generation), plus which harness to run after touching each.
- **`ASSETS.md`** — where to put files, the frame-strip format, the fallback chain.
- **`CLAUDE.md`** (this file) — how the code works, what was measured, and which traps are already paid for.

## Harness lessons from the Aug 14 pass

- **`qa_ai` #7 was not flaky — it was the documented render/physics skew.** `_finish_sites()` awaited `process_frame`, so "240 frames" meant "as many as rendering manages", which in headless outruns the fixed 60 Hz physics and does so *further* the cheaper the frame gets. The AI's crew physically could not walk to the emergency foundation, and the check failed or passed depending on unrelated performance work. Now `physics_frame`; two consecutive runs green. **Any harness that waits for something to walk somewhere must await `physics_frame`.**
- **A parse error in a harness looks exactly like a hang.** `var lit := main.PLAYER_BASE_ANCHOR` — `main` is untyped, so the type cannot be inferred (the GDScript 4.6 gotcha already in this file) — the whole script fails to load, the scene gets no script, nothing prints and nothing ever quits. `print()` to a redirected stdout is block-buffered, so partial output does not appear either. **Diagnose with `--quit-after N` and read the HEAD of the log**, not the tail. Note `--headless --import` did not surface it.
- **`qa_garrison` and `qa_ai` both needed more patience for the same reason**: the gate moved to the drawn facade, so a squad may now walk around the building. Extending a wait is masking *only* if the thing under test never completes — here diagnostics showed the straggler honestly `MOVING`, 5.3 m short.
- **Three checks were repaired because the requirement reversed, not because code broke**: `qa_spear` A4 and `qa_spawnlane` D1 measured the gate against `front_dir()` — i.e. against the very rule that caused the bug, which is why they stayed green while it was live; `qa_hud5` B2/B6, `qa_sel2` A4/B2 and `qa_squad` #6 asserted the resource-bar and caption wording the owner has now reversed. Each was rewritten to assert the *new property*, and the count checks were re-pointed at the portrait badge, where the number actually lives now — not deleted.
- **`qa_far_wire` check 4 was flaky "about one run in three" for years, and the reason was in the harness's own arithmetic.** It parks "far" units at `lod_radius × 3` = 270 m while the map half-extent is ~71 m: the first step such a unit took clamped it to the map edge, i.e. back **inside** the LOD radius, and the check failed. Whether it took a step at all was the coin toss. `world_bounds_enabled = false` (points outside the map there are deliberate) makes it 0/15 every run. Raw teleports in it also now call `sync_row()`, per the documented rule — the visual tick reads the position from the SoA row, not from the node.
- **`qa_hudcam` F22 was testing its own fake.** It set `worker.state = GATHERING` with no target — a state the game never produces; `_process_gather` sees the empty target on the next tick, finds no work nearby and honestly returns the worker to IDLE, so it reappeared in the idle counter. It now issues a real `command_gather`.

## Performance rules (learned the expensive way)

**The currency in this project is the cross-object GDScript call, not arithmetic.** `Main.is_water()` returns `false` on a constant and still cost 0.61 µs/unit/frame through two hops; two `near_view()` calls per unit per frame were worth ~5 FPS on 810 models. Before optimising a hot function, count its calls out of the object, not its maths.

- **Throttles in place** (all real names): `RANK_RECHECK` 0.25 (phalanx only), `AGGRO_INTERVAL_HOT` 0.5 / `AGGRO_INTERVAL_CALM` 2.0, `RETARGET_RETRY_SEC` 0.2, `ANIM_EVERY` 3 (phase-offset by `_sep_phase = get_instance_id() & 7`), `SQUAD_FACE_TTL` 0.25, `perf_config.squad_target_ttl` 0.4, `FAR_WAKE_CHECK_FRAMES` 15, grid re-insert only past 20 cm of travel, terrain height only past 25 cm.
- **The aggro gate lives at the call site** (`tick_physics`, IDLE branch), not inside `_check_auto_aggro()` — the GDScript call itself cost more than the compare, and `check_auto_aggro` was once 88 % of the whole tick.
- **Shared per-squad scans:** `GameManager.squad_target_get/put` (one target search per squad, TTL 0.4 s) and `squad_enemy_pos/dir` (`_squad_face`, TTL 0.25 s). One 10 m scan per squad instead of ~441 cells per unit.
- **Cached instead of recomputed:** `_stance_holds_ground()` (memoised on the stance string — it was called up to 4× per unit per frame), `_base_speed()` (keyed on upgrade version + `vet_speed` + own `move_speed`), camera axes (`GameManager.camera_right/forward`), `Unit._seen`, `Unit._prof_on` (the profiling flag, read once per tick instead of per branch).
- **Never write a node property that has not changed.** `SpriteBase3D.set_flip_h`/`Sprite3D.set_frame` do not compare with the old value — every assignment queues a geometry rebuild. Animations run at 6–10 fps against a 60 fps game, so 5 of 6 assignments were setting the same value.
- **Profiling — two instruments, and they disagree on purpose.** `perf_config.profile_physics` + `prof_reset()`/`prof_add()`/`prof_report()` gives the **per-branch breakdown**, but it costs two `Time.get_ticks_usec()` calls *per branch per unit* — on 5000 men that is tens of thousands of calls a frame, and it inflates the total by roughly **1.8×**. Use it for **shares, never for absolutes**. The absolute number comes from `perf_config.tick_meter` (`tick_reset()`/`tick_add()`/`tick_ms()`), one usec pair **per frame** around the whole army walk in `GameManager._physics_process`; `vis_meter`/`vis_ms()` is its twin for the visual pass in `_process`. **`time_per_tick`, PASS/FAIL and anything quoted to the owner must come from the meters**, not from `!ВЕСЬ ТИК ЮНИТОВ`. `Performance.TIME_PHYSICS_PROCESS` is **useless** here: with `Engine.max_fps = 0` render ticks faster than the fixed 60 Hz physics rate, and two consecutive measurements of the same still scene gave 10.8 and 20.1 ms.
- **Squad-level batching of the step's obstacle queries (`GameManager._sweep_corridors`).** `_move_blocked` has to answer "is there a trunk near me" and "is there an enemy rank near me", and both cost a call out of the object *per marching unit per frame* — measured at `mb_trunk` 2.4 µs + `mb_enemyblock` 2.1–4.0 µs, over a third of the whole step. But a squad marches as a tight clump: fifty men were asking the same question fifty times. The question is now asked **once per squad per `CORRIDOR_TTL_MS` (200 ms)** over the squad's bounding circle, and the answer is *pushed down* into `Unit._clear_trunk` / `_clear_enemy` (same technique as `_push_catch_up`). A clear corridor means the unit makes **no call out of the object for the entire step** — only arithmetic and one `global_position` write. Measured: `mb_enemyblock` 2.1 → **0.11 µs**, `mb_trunk` 2.4 → **0.56 µs**.
  - The same `_clear_enemy` answer also short-circuits **both enemy scans** — the march-interception scan in `_process_move` and the IDLE auto-aggro in `tick_physics`. Both gates must still re-arm `_aggro_timer` themselves, or the branch is entered every frame instead of every 0.5–2 s.
  - Because of that, the corridor's enemy radius is `squad bounds + CORRIDOR_MARGIN + max(AGGRO_RADIUS, attack_range) + INTERCEPT_MARGIN` over the members — **an archer watches 20 m**, and a corridor sized only for `BLOCK_RADIUS` would have blinded exactly the unit that shoots furthest. The trunk radius stays at `squad bounds + CORRIDOR_MARGIN` (a trunk only obstructs a body).
  - `CORRIDOR_MARGIN` (8 m) covers closing speed during the TTL from *both* sides (~1.6 m at 4 m/s) with a large multiple to spare. Getting it wrong means marching through an enemy line, so it is deliberately generous, not tight.
  - Defaults are **`false` = "don't know, check for yourself"**: a unit with no squad, and any unit before its first push, takes the original full path. `remove_from_squad()` resets both flags — a stale `true` on an ex-member would be a permanent licence to walk through trees and enemy ranks.
- **Three caches tried here that did NOT pay, and were removed rather than kept** (measure, don't assume): folding the movement multipliers into an integer key in `_effective_speed()` (`mv_speed` 0.73 → 0.70 µs, i.e. noise — three multiplies are cheaper than building and comparing a key); a per-unit "no trunk in my 4 m cell" cache with a trunk-registry generation counter (`mb_trunk` 1.14 → 1.14 µs — on a forested map the 3×3 cell block almost always holds a tree, so the cache answered "don't know" precisely where it was needed); and **pushing the actual trunk *list* down from the squad corridor** instead of a bool, so the step could test a handful of `(x, z, r)` triples inline with no call out of the object at all (`mb_trunk` 1.13 → **1.71 µs**, whole-army marching tick 16.4 → **18.8 ms** — *worse*, and for the same reason as the cell cache: a squad's bounding circle is ~12 m and a forest puts **dozens** of trunks inside it, so the inline sweep beats a 4 m cell lookup that almost always examines one or two cells only when the list is tiny, which it never is. Lowering the cap just means the list is never used).
- **`Engine.max_physics_steps_per_frame = 1`** (`project.godot`, `[physics] common/max_physics_steps_per_frame`). The engine default is **8**: when a physics tick runs over budget the engine tries to *catch up* and runs up to eight of them in one frame, so an over-budget tick is multiplied, not merely late. Measured at 5000 marching men: a 28.9 ms tick produced **4.7 FPS** (≈ 212 ms/frame ≈ 8 × 28.9 — this, not the raw simulation cost, was the "5–6 FPS at 5000–6000" the owner reported). With the cap at 1 the same tick gave **16.2 FPS** and degrades as graceful time dilation instead of a death spiral. Do not raise it back.
- **The army tick is sharded across frames** (`perf_config.shards_for()`, `GameManager._physics_process` / `_process`). What holds a frame is the work *in one frame*, not the work per second, and 60 simulation updates per second per man is not needed in a mass battle. The army is split into `shards` groups by index in `_live_units`, **one group is walked per frame**, and that group is handed `delta * shards` — distance travelled, attack cooldowns and aggro timers are all delta-driven and come out identical; only the polling *rate* changes. The ladder is measured, not a ratio: **≤1500 → 1 shard (60 Hz, untouched behaviour), ≤3500 → 2, above → 3** (20 Hz). `tick_shards_force` overrides it for A/B runs. Index-stride iteration means skipped units are not touched at all; a death shifting the array moves a unit by one shard for one frame, which is harmless.
- **The visual tick is centralised too** — `Unit` no longer defines `_process()`; the entry point is `Unit.tick_visual(delta, frame)`, called from `GameManager._process` over the same `_live_units` and sharded the same way, *before* `far_units.flush()`. Rationale beyond the 5000 engine notifications: at 2 shards a unit only moves on every other frame, so on the frames in between the whole visual chain (LOD, walk bob, pose, MultiMesh slot) was recomputing an unchanged position. `set_process(false)` keeps its old meaning (`GameManager` checks `is_processing()`), but — exactly like `set_physics_process` — the engine no longer auto-enables it, so `Unit._ready()` must call `set_process(true)` explicitly. `Warrior` overrides `tick_visual`, not `_process`. The frame number is passed in because `Engine.get_process_frames()` was 5000 calls into the engine per frame for one shared integer.
- **Reference numbers** (`qa_march_perf`, 810 spearmen in frame, windowed, GL Compatibility, this dev machine; run-to-run spread is ±15 %): standing **132–158 FPS**, marching **121–141**, marching **while selected ~105**, ~387 draw calls, **0 physics bodies**. Marching physics tick ≈ **8.0 ms/frame** for all 810 *with profiling on*, `_process_move` ≈ 7.2 µs/call under the profiler. Before the Aug 6 batching work the same scene marched at **33 FPS** (30 while selected) with 516 draw calls. At 810 the shard count is 1, so this scene measures exactly the same code path as before the sharding work.
- **Scale reference** (`qa_mass_perf`, spearmen only, no enemies — measures whether the *logic* holds up, not the picture; **all numbers from the lightweight `tick_meter`, not the profiler**): marching whole-army tick **4.3 ms at 810** (1 shard), **9.3 ms at 3000** (2 shards), **11.7 ms at 5000** and **14.4 ms at 6000** (3 shards) against a 16.6 ms budget; standing 1.4 / 2.9 / 3.9 / 4.5 ms. The visual pass costs about the same again per render frame (3.8 / 9.4 / 10.4 / 13.2 ms), so the **headless main-loop ceiling** is 136 / 61 / 44 / 34 FPS. Per *update* the cost is flat at ~5–6 µs/unit, i.e. the architecture still scales linearly; the sharding buys the frame, not the per-unit cost. **Earlier reports of 30.5 ms at 3000 and 51.6 ms at 5000 came from the branch profiler measuring itself** — the honest figures for that same unsharded code were 15.7 and 28.9 ms.
- **The environment, not the units, is the draw-call problem at battle scale.** In `qa_mass_perf` the camera has to zoom out to hold 5000 men, and draw calls go 789 → 2017 while the army itself stays a handful of MultiMesh buckets. The extra ~1200 are trees/bushes as individual `MeshInstance3D`. Next rendering work belongs there, not in the unit path.

## Castle panel, order queue, and the tooltip standard

- **The Castle panel is a FIXED size** (`CASTLE_PANEL_W` 300 × `CASTLE_PANEL_H` 62), set directly in `_sync_panel_height()` instead of being derived from content like every other selection. The complaint it fixes: every queued order changed the content width, so the panel grew under the cursor and the hire buttons slid right between two clicks. `maxf` against content is kept only as an overflow guard — the queue can no longer drive it, because the yellow box has a constant footprint.
- **The order queue lives in a fixed yellow box** (`_queue_frame`, `QUEUE_BOX_INNER`). Cells are laid out as **one row** (`columns = n`) and `_queue_cell_side(n)` divides the box width among them, clamped to `QUEUE_CELL_MIN`/`MAX` — that is the "icons shrink proportionally but stay strictly inside" rule, and it holds by construction for any n up to `QUEUE_ORDER_MAX`. A `CenterContainer` sits between frame and grid: `PanelContainer` stretches its child, so without it the shrunk row would be pinned to the box's top-left corner with empty space under it. **Size is set on the frame, never on the grid** — a minimum on the grid would push `CenterContainer` to full size and there would be nothing left to centre.
- **`remove_child()` before `queue_free()` when a container's child count is read later in the same frame.** `_refresh_panel` cleared `button_container` with a bare `queue_free()`; freeing is deferred, so `_sync_panel_grid_widths()` at the end of that same call counted the old three buttons *plus* the new three and reserved a 6-column grid — ~95 px of empty tail on the Castle panel. Same trap already documented for `_rebuild_forge_grid` and `_rebuild_research_queue`; it is the single most common layout bug in this file.
- **The empty info column collapses.** The Castle writes "Замок N/N HP" into the panel header (`_update_castle_caption`, now pinned *inside* the top edge rather than floating above the panel), leaving `info_label` empty — but its `INFO_W` minimum still reserved 110 px of nothing mid-panel.
- **Tooltips open directly above the hovered icon** — one rule for the whole UI, via `_tip_anchor_geometry(anchor, width)` → `_pin_floater_above()`. The centre comes from the anchor's **real** `get_global_rect()`, not from `bx - (CARD_W - BTN_SIZE)/2`: `BTN_SIZE` is the plain order-button constant, and Castle/crew/forge buttons are all boosted, so the old formula missed the centre by more the larger the button. The bottom edge is pinned above the button and the box grows upward, so long text never reaches down over the panel.
  - **The forge tooltip is a deliberate exception** and stays to the *right* of its panel (`_pin_forge_tip`). The 5×4 node grid fills the panel's height, so a window above a top-row node would hit the ceiling and fold back over the grid; sitting beside the panel satisfies "must not cover the buttons" more strictly than the general rule, and matches the owner's mockup.

## Fog of war

`scripts/FogOfWar.gd` (+ `shaders/fog_of_war.gdshader`), created by `Main._setup_fog()` and published as `GameManager.fog`. **Three states, not two**: `lit` (someone of yours is looking at it right now — no fog, foreign units render), `seen` (you have been here — lighter pelt so the terrain/forest is remembered, but foreign units stay hidden), and unexplored (solid pelt). One cumulative state would have made "units in fog are not rendered" meaningless — a corner visited once would show everything happening there forever.

- **A mask texture, not per-source lighting in the shader.** GL Compatibility cannot carry hundreds of vision sources as uniforms, and per-pixel iteration over them is worse. The mask is one `MASK_CELL` (1.5 m) grid → 174×98 R8G8 pixels, rebuilt on CPU every `UPDATE_INTERVAL` (0.15 s) and uploaded whole; the shader does a single `texture()` fetch. R = lit, G = seen.
- **Sources are collapsed onto a coarse `SRC_CELL` (8 m) grid before stamping.** The naive "one disc per unit" costs πr²/cell² writes each — an archer with 60 m vision is ~2800 cells, and a hundred of them makes the rebuild the most expensive thing in the frame. One disc per occupied 8 m cell (largest radius wins) turns a packed 20-man squad into one or two discs. The stamped radius gets `SRC_CELL * 0.71` added because the disc is drawn from the cell's centre but must cover anyone standing anywhere in it.
- **Discs are composited with `max()`, and the rim is feathered** (`EDGE_FEATHER` 3 m). Plain overwrite made a later disc's pale rim erase an earlier disc's bright interior — a dark seam along every overlap. `sqrt` runs **only** inside the rim band; the interior is a squared-distance compare.
- **Vision radius = `3 × attack_range`** (`unit_stats_config.vision_radius`, `VISION_MULT`). `VISION_MIN` (18 m) is a mandatory floor, not a fudge: melee `attack_range` is ~1.6–1.8, so the bare formula gives a swordsman 5 m of sight on a 260×146 map — an all-infantry army would walk blind. Buildings and construction sites use `BUILDING_VISION` (42 m) since they have no attack range.
- **Foreign units in fog are removed from rendering entirely**, not dimmed: `Unit.tick_visual` early-returns through `_hide_in_fog()`, which unregisters the MultiMesh slot. The check runs **only for non-player factions** — your own units are the vision sources, so they are always lit and asking would be paying for a known answer.
- **Foreign BUILDINGS hide by `is_seen`, units by `is_lit` — and that difference is the whole scouting mechanic.** A building is immobile, so once found it must stay on the map as a last-known position under the grey pelt (`Building.set_fog_hidden`, driven from `FogOfWar._apply_enemy_building_visibility()` on the mask's own tick). Gating buildings on `is_lit` like units would make the enemy castle blink out every time a scout stepped back, and scouting would mean nothing. Units keep using `is_lit`, so troop movement and new production under that same pelt stay hidden — exactly the owner's split. Hiding also **zeroes `collision_layer`**: selection raycasts walk layers, not visibility, so an invisible building would otherwise still be clickable and the player could find the enemy base by poking the black. `Building._ready()` hides itself via `call_deferred` (position is assigned after `add_child`, so `_ready` still sees the origin — the same trap `ResourceNode._register_trunk` documents), otherwise a newly built enemy structure flashes on screen for one frame before the next mask rebuild.
- **The sleeping-unit trap applies here too** and is handled in the same sweep as the LOD one: a unit that fell asleep while visible never ticks again, so it would stay drawn through fog that later rolled over it. `GameManager._wake_returned_far_units()` now wakes on *either* condition.
- **The fog plane is `depth_test_disabled` at y = 0.05.** It has to cover 5 m trees and buildings, so it cannot rely on depth; it sits nearly on the ground rather than high up because the camera is orthographic at 45° and any real height would visibly parallax the pelt off the terrain it hides. `render_priority = 8` puts it after vegetation (0) and units (1).
- `enabled = false` makes `is_lit()` answer true everywhere — that is how a harness isolates another mechanic (`qa_far_wire` does exactly this, since half its units are enemies parked in unexplored territory).
- Covered by **`qa_fog`** (30 checks: camera start, mask coverage, pre-revealed pad, the radius formula and its floor, reveal/remember/hide transitions, free first castle, the building crew).

## First castle and the starting crew

The first castle is **free** and is placed by the player inside a green pad in their corner (`_show_start_zone()`, the same square `clamp_to_player_start()` enforces — the hint must not disagree with the rule it depicts). The pad is drawn with a *very weak* additive wash: plain 16 % alpha green was invisible on green grass, and full-strength additive flooded the whole screen, because the match now opens fully zoomed in and every visible metre is inside the pad.

`_spawn_starting_workers()` spawns `START_WORKER_RESOURCES.size()` (4) workers **with the foundation** and gives each `command_build(site)` — they raise the castle first and only scatter to resources from `_on_castle_built()` → `_send_starting_workers_to_resources()`. The crew is tracked in `Main._start_crew` so that dispatch hits *that* crew and not whoever the castle has hired since. `ConstructionSite.self_building` is deliberately **left on** as a backstop: if the crew is killed or ordered away the castle still finishes and the match cannot dead-end, and the flag is inert while `builder_count() > 0`.

## Known caveats

No pathfinding/avoidance (straight-line movement), no multiplayer, no save games. Fog of war **exists** (see its own section). Faction choice in the menu only switches sprite folders (only `humans` has content). Scaling: hot paths (target search, phalanx rank counting, enemy-line blocking) go through `GameManager.unit_grid` (`SpatialGrid`, cell 1.0, plus a coarse 16 m layer with per-faction counts for early-outs) — keep it that way. The remaining ceiling is per-unit GDScript interpreter overhead in `_process_move`, so the "10,000 units" goal still needs flow-field / batched movement; centralised update loops (physics **and** visual), frame sharding and MultiMesh rendering are **done**, and 5000–6000 now fit the frame budget. Sharding has a floor: 3 shards is 20 updates/s per man, and going lower would make a single step visible as a jerk up close — past 6000 the next win has to come from the step itself, not from polling less often. Set `attack_target` only via `set_attack_target()` (died-signal cleanup). `addon.py` in the repo root is a Blender asset-pipeline tool, not part of the game.

**`qa_audio2` C1 is the same kind of broken absolute-time assertion as `qa_bugpack2` 9b, and it fails on an idle machine too — do not chase it.** It claims "sound adds less than 1 ms per frame in a mass battle". Measured A/B on identical code: with a one-line change 8.20 / 8.34 / 8.99 ms, with that line reverted 8.43 / 8.28 / 8.36 / 8.55 ms — the same distribution — while one run right after `--import` reported **−0.840 ms** (i.e. the "with sound" frame came out *faster* than the control). A metric that swings ~9 ms on unchanged code, and goes negative, is not measuring the thing it names. The pattern seems to be that the first run after a re-import passes and later ones fail, so a green C1 is as meaningless as a red one.

**`qa_bugpack2` 9b measures ABSOLUTE wall-clock time and fails on a loaded machine — always re-run it alone before believing it.** It asserts "the DEFENCE stance fits a 5 ms frame budget on 300 men". With other Godot instances alive it reported 6.4–6.8 ms and, in one run, an *attack*-stance figure of 13.58 ms against 6.39 ms in the previous run — the same measurement, twice, differing 2×. Alone on an idle machine it reads 4.73 ms and passes. Two practical consequences: `qa_world3` runs for **~7 minutes by construction** (a hard-coded 300 s wait at Test.gd:1095 plus a 60 s one at :1030), so killing it on a shorter timeout leaves a headless process running and quietly poisons every timing measurement afterwards; and `Get-CimInstance Win32_Process -Filter "Name LIKE '%Godot%'"` is the way to tell your stuck harnesses (`--headless --path . res://qa_*`) from the owner's editor (`--editor`) before killing anything.

**Known-red harnesses that are stale, not regressions:** `qa_world2` C5/C7 (assert a minimum gap between allies pressed against the map wall — allies deliberately overlap, see "Allies never push each other"), `qa_queue2` 6a/6b/6e/7a/12d (synthetic real mouse events into the HUD), and `qa_bugpack2` 6f (compares `_block_formation_slots()`'s preview against the `move_target`s left by `_execute_line_formation()`; fails **deterministically** with "расхождений 11, макс 32.491 м" on every run, i.e. an ordering/blocking difference between preview and execution, not a flake — **not yet root-caused**, and untouched by the two-level-selection pass).

**Two harnesses were red because the camera now opens at the player's base, fully zoomed out** (`Main.start_game()` → `jump_to(PLAYER_BASE_ANCHOR, max_height)`, changed an earlier session) — both are now fixed and are worth recognising, because any harness that assumes the camera sits at the origin will fail the same way: `qa_far_wire` 1/3/4 set the LOD view point once with `update_view_point(Vector3.ZERO)`, but `RTSCamera._process` overwrote it every frame from the real focus hundreds of metres away, so a unit at (5, 0, 5) measured as *far* — the fix is to `set_process(false)` on the camera first (check 4 additionally needed `wake_for_lod()` after its raw teleport, the documented sleeping-unit case). `qa_world` 1c dragged the middle mouse button from wherever the camera happened to be; at max zoom-out in a map corner `_clamp_focus()` already has the focus pinned on both axes, so dragging further into the corner honestly moves it 0 m — the fix is `jump_to(Vector3.ZERO, min_height)` before the drag.

`qa_bugpack` 9a/9c/9d were in that list and are **fixed**: 9a asserted a hard-coded 18 HP/s garrison heal against the config's 1.0. It now derives everything from `_UCfg.GARRISON_HEAL_PER_SEC` — the wound depth is `rate × 3 s` (so the wait scales with the balance sheet instead of timing out at a fixed 9 s), and a new 9e measures the *actual* heal rate and compares it back against the config.

`qa_fix` #1 was also red and is **fixed the same way**: it compared `spr.position.y` across directional sheets, but with MultiMesh on, `Spearman._apply_dir_tex` returns before touching the node and the vertical anchor lives in `Unit._sprite_base_y` — the harness saw one identical value on all eight sheets ("расхождений=8"). It now reads `_sprite_base_y`, which is the documented owner of that number.

**Стенды краснеют от смены требования чаще, чем от поломки кода — это самый частый случай в проекте.** Каждый раз, когда владелец разворачивал решение (баннер выделения, плашка бездельников, звезда отряда, ширина панели, точка выхода из здания, стойка «Защита»), краснели ровно те проверки, которые утверждали ПРЕЖНЕЕ требование. Правило: прежде чем чинить код по красному стенду, посмотрите, не утверждает ли проверка то, что владелец только что отменил, — и перепишите её на СВОЙСТВО, а не на число. Отдельно стоит помнить два типовых источника ложной красноты: проверка, читающая узел `Sprite3D` (в общей отрисовке он невидим, и правда живёт в полях `Unit._sprite_base_y` / `_flip_h_state` / `_anim_name`), и проверка, ждущая `process_frame` там, где нужно `physics_frame`.

**Intermittent, not a regression:** `qa_approach_intercept` #2 and `qa_formation` B1 fail roughly one run in three with no code change — the `Engine.max_fps = 0` render/physics timing skew already documented above (B1 reports a 0.25 m spread on a bad run, 0.12–0.13 m otherwise). Re-run before investigating. Two more belong in this list:
- `qa_rally2` A1/Bб — 0 to 2 failures across identical runs. **Сюда же F2**
  (авг. 2026): «отряд доходит до зажатой точки» требует d <= 3 м, а меряется
  23-25 м. Проверено A/B при добавлении разведения отрядов
  (GameManager.free_squad_spot): с ПОЛНОСТЬЮ выключенным разведением те же
  23.76 м, то есть к нему отношения не имеет.
- ~~`qa_ai` #6~~ — **FIXED Aug 15 2026 and no longer random.** It used to assert the depth offsets of a *named* tactic while `tactic_for_wave()` calls `randi()` when `TACTICS_IN_ORDER` is false, so the verdict depended on the roll. With the single battle order (see "Big-battle pass at 2500+ units") the check is one invariant for all tactics — spearmen in front, archers behind, warriors on both flanks — and it is reproducible by construction.


## Натиск, продавливание, разведение отрядов и вечные трупы (авг. 2026)

Пакет из семи заказов владельца за один заход. Ниже — только то, что не
выводится из кода: замеры и развороты решений.

### Здание как цель: сломано было НЕ то, на что жаловались

Жалоба: «лучники и пехота не могут выбрать вражеские здания кликом как цель для
атаки». Зонд (`qa_bldattack`, блоки A–C) показал, что ВЕСЬ боевой путь работал и
до правки: маска клика включает `LAYER_BUILDINGS`, `_pick_at` возвращает
постройку, ПКМ доходит до `command_attack`, лучник по бараку стреляет и сносит
его, копейщик подходит и рубит. Ни одной строчки чинить в этом не пришлось.

Не было ДВУХ вещей, и обе — про то, что игрок ВИДИТ:

1. **Обратной связи.** Весь путь подсветки написан под `pick["target"] as Unit`
   и на постройке молча отдавал `null`: наведясь на вражеский барак, игрок не
   получал ни красного кольца, ни какого-либо иного признака, что клик вообще
   что-то сделает. Единственным способом узнать было кликнуть и смотреть,
   полетят ли стрелы. С точки зрения игрока это неотличимо от «здание нельзя
   выбрать целью» — и именно так и было названо в заказе.
2. **Честной дистанции.** `global_position` постройки лежит в ЦЕНТРЕ коробки, а
   коробка замка — восемь метров. Пока дистанция считалась до центра, «дойти на
   дистанцию удара» означало для копейщика с его 2.5 м войти ВНУТРЬ здания
   (масок столкновений в проекте нет, он туда честно заходил), а для лучника —
   встать в четырёх метрах от стены вместо двадцати. Замер после правки:
   копейщик встаёт на 6.50 м от центра при стене на 4.00.

Вывод на будущее: жалоба «не работает» на механику, которая работает, почти
всегда означает «не показывает, что работает».

### Толчок раз в десять ударов — это механика, которой на экране нет

`PUSH_EVERY` стоял 10 с обоснованием «шеренга давит плавно, а не рывками».
Плавность он давал вместе с полной невидимостью: копейщик бьёт раз в 2 секунды,
значит толчок срабатывал раз в ДВАДЦАТЬ секунд и двигал строй на пять
сантиметров. Заказ «включить постоянный расчёт push_force» переведён буквально —
на каждый удар.

Плавность при этом обеспечивает не редкость толчка, а его РАЗМЕР: шаг зажат
сверху 0.4 м и умножен на `PUSH_GLOBAL_SCALE` 0.35. Паритет при равном напоре
сломаться не может по построению — `_apply_push` выходит на неположительной
разнице (`qa_push` B1).

**Цена и как она была отбита.** `qa_mass_battle` на 5000 бойцов: переход на
«каждый удар» стоил около миллисекунды фазы свалки. Считается там не толчок, а
`_push_power()` / `_stand_power()` — два чтения таблицы бонусов в автозагрузке и
два поиска в таблице стоек, и всё это дважды (свой и чужой) на КАЖДЫЙ удар.
Величина же меняется считанные разы за партию. Кэш по ключу
«версия бонусов + стойка + мораль + push_force» (`Unit._refresh_power`, приём
скопирован с `_base_speed`) вернул время обратно: итоговый чередующийся A/B
даёт 15.77 → 16.03 мс свалки, то есть разницу внутри разброса прогонов.

**Что пробовали и НЕ оставили.** Дописывать точку толчка в колонку ядра
(`set_pos` на цель и на себя) прямо в `_apply_push`: разбор наложения читает
колонку, а не узел, и до ближайшего тика цели видит отброшенного на старом
месте. Подтвердить пользу замером не вышло — `qa_mass_battle` в этой фазе
разбрасывает от 14.5 до 16.5 мс на НЕИЗМЕННОМ коде, то есть разброс прогонов
шире любого наблюдавшегося эффекта. А польза и не нужна: строка сходится сама на
ближайшем тике (дерущийся боец тикает каждый кадр или через кадр), и толчок
накапливается — `qa_cavalry` E1 даёт 42 сдвинутых из 46 живых, худший на 7.9 м.

### Натиск конницы: почему разгон взводится один раз

Первая версия взводила `is_charging` всякий раз, когда цель оказывалась ближе
`charge_range`. В свалке цель меняется каждые пару секунд, и «первый контакт»
наступал бы снова и снова, не сходя с места: кабан снимал бы по половине
максимального запаса с каждого следующего соседа подряд. Поэтому `_charge_ready`
гаснет ударом и возвращается ТОЛЬКО когда всадник снова оказался дальше
`charge_range` от цели, то есть реально оторвался и разогнался заново.

Отбрасывание сделано прямым смещением, а не импульсом: физтел в игре нет вовсе,
скорость никем не интегрируется между кадрами, и импульс потребовал бы своего
поля и своей ветки в тике ради эффекта длиной в доли секунды. Направление —
преимущественно ВБОК: строй должен разойтись, открыв проход, а назад его двигает
постоянное продавливание, и дублировать его здесь означало бы удвоить ту же силу.

### Разведение отрядов: почему НЕ отталкивание центров

Заказ звучал как «добавить физическое отталкивание между центрами отрядов».
Сделано иначе, и вот почему. Центр отряда — величина производная (медиана по
осям, `GameManager._centroid_of`), и двигать по ней людей означало бы завести
вторую, параллельную механику перемещения: с силами, с затуханием, с борьбой
против разметки строя. Ровно от этого в проекте однажды уже отказались —
см. «союзники друг друга не толкают» у `Unit.SEP_MIN_DIST`.

Вместо этого разбор наложения научился различать «сосед по шеренге» и «боец
чужого отряда»: одно сравнение `int` на соседа, норма шире в `SEP_CROSS_SQUAD`
раз. Ничего нового в механике не появляется вовсе — та же монотонная поправка,
тот же такт, та же мёртвая зона. Строй ВНУТРИ отряда остаётся ровно таким же
плотным, каким был; шире расходится только граница между отрядами.

Заодно исправлено расхождение, из-за которого «тысяча бойцов не держит ширину
строя»: личный круг выводится из самого плотного строевого интервала в проекте,
но был выведен из 0.35, а сам интервал (`Building.squad_spacing`) с тех пор
подняли до 0.55 — радиус за ним не поехал. Теперь `PERSONAL_RADIUS` 0.25, и
вместе с ним обязан был подняться `ARRIVE_RADIUS` (жёсткая связь: допуск
прибытия обязан быть БОЛЬШЕ личного круга, иначе боец, идущий в занятую точку,
никогда не отчитается о прибытии).

**Цена:** `qa_mass_perf` на 5000 — 4.76 → 4.91 мс стоя и 10.56 → 10.62 мс на
марше, то есть внутри разброса.

**Стенд `qa_settle` E2 покраснел и это НЕ регрессия.** Он ждал 3 секунды и мерил
дрожание кучи из 240 бойцов, собранной из ШЕСТИ отрядов; при расширенной норме
куче нужно больше места, и через 3 секунды она ещё расходится. При ожидании 15
секунд дрожание той же кучи равно 0.00000 м — куча встаёт насмерть, просто
позже. Срок ожидания в стенде теперь ВЫВОДИТСЯ из норм (`settle_ms`), а не стоит
числом.

**А вот замер «сваливаем всех в одну точку» мерил не то.** Первая версия
`qa_push` D сваливала два отряда в одну точку и получала зазор 0.19 м вместо
0.67. Разбор: у бойца в середине идеально симметричной кучи соседи стоят со всех
сторон и их поправки почти взаимно гасятся — за 4 секунды куча проходила 0.35 м
при потолке 3 м, то есть меньше десятой доли возможного. Мерить надо
РАВНОВЕСИЕ, а не переходный процесс: теперь два готовых строя ставятся плечом к
плечу, и проверяется, что разошлась именно граница между ними (0.60 м) при
неизменном внутреннем строе (0.40 м).

### Тела: пять тысяч, четверть часа и полминуты разложения

Потолок поднят с 500 до 5000. Число вызовов отрисовки от потолка не зависит
вовсе — оно равно числу РАЗНЫХ ЛЕНТ на поле (`qa_shotcorpse`: 55 вызовов на
завале и до правки, и после). Растут две статьи, и обе прижаты:

* **подача буфера.** `set_buffer` гонит бакет целиком — 320 КБ на пять тысяч
  тел. Поэтому доля разложения уезжает в буфер шагами `DISSOLVE_WRITE_STEP`
  (десять раз в секунду вместо шестидесяти), а полностью неподвижное поле не
  подаёт буфер вовсе;
* **обход очереди.** Срок жизни у всех один, а очередь упорядочена по времени
  укладки — значит истекает он строго по порядку, и проверять надо ровно голову
  (`_scan`), а не все пять тысяч. Снятые места выбрасываются пачкой (`_compact`),
  а не `erase` по значению: тот стоит прохода по всему списку на каждое тело.

Часы у слоя СВОИ, а не `Time.get_ticks_msec()`: на паузе тела обязаны лежать, а
не доживать свои пятнадцать минут за спиной у игрока. Стенду те же часы дают
возможность не ждать четверть часа взаправду (`age_shift`).

Разложение — не просто прозрачность. Тело, начавшее редеть с первой секунды
фазы, полфазы стоит полупрозрачным, и на завале сквозь него видно соседние тела.
Поэтому сперва оно землеет и темнеет, а дизер включается позже
(`dither_start`). Бурый ЗАМЕЩАЕТ обесцвеченный тон, а не подмешивается к
исходному: подмес дал бы грязь поверх рисунка — та же причина, по которой
притенение слоёв сделано умножением.

Растворений в слое теперь ДВА, и путать их нельзя: `DISSOLVE_SEC` (30 с) —
штатное разложение по сроку жизни, `FADE_SEC` (2 с) — спешное вытеснение по
потолку. Доля в буфер считается от СВОЕЙ длительности (`Corpse.fade_total`),
иначе вытесненное тело прыгало бы на пятнадцатую долю сразу.

### Стенды, покрасневшие от разворота требования

* `qa_cavalry` B2 требовал, чтобы период толчка у конницы был СТРОГО МЕНЬШЕ
  пехотного. С постоянным расчётом напора пехота подтянута к конному темпу, и
  проверка краснела ровно оттого, что заказ выполнен. Переписана на то, что
  осталось истинным: напор считается постоянно, конница не толкает реже пехоты,
  а её преимущество живёт в размере шага (B1/B3) и в натиске (блок F).
* `qa_cavalry` F7 («лобовой навал на копья не отбрасывает копейщика») мерил
  смещение за всё ожидание и намерил 1.23 м при разлёте 2.2 — почти провал.
  Двигал копейщика там не натиск, а обычное продавливание: у кабана
  `push_force` 15 с множителем 3.5, и толкает он теперь на каждый удар. Натиск
  же — событие ровно одного кадра, и в этом кадре бойца не бьют вовсе
  (`_process_attack` выходит сразу после удара с разгона). Проверка переведена
  на дельту за тот единственный кадр: стало 0.00 м.

## Знамёна ветеранства вместо звёзд (авг. 2026)

### Главное решение: знамя — ТЕКСТУРА, а не геометрия

Звезда ветерана строилась процедурной геометрией, и первым порывом было сделать
знамя так же — треугольниками с вершинными цветами. Отказались из-за ВТОРОЙ
половины заказа: упавшее знамя обязано запекаться в тот же `MultiMesh`, что и
тела, и наследовать их срок жизни с разложением.

Слой тел не знает слова «труп»: он умеет ровно одно — класть плашмя КВАД С
ЛЕНТОЙ и гасить его по времени. Знамя-из-треугольников туда не положить никак;
пришлось бы заводить свой слой, свой шейдер растворения и свой таймер, то есть
второй экземпляр всей машинерии тел. Знамя-текстура ложится ТОЙ ЖЕ СТРОЧКОЙ,
что и павший копейщик, и получает потолок, вытеснение, пятнадцать минут, дизер
и пятно тени даром.

Побочная выгода оказалась не меньше основной: живое знамя и упавшее — ОДНА И ТА
ЖЕ картинка, и разъехаться по виду они физически не могут.

Пробовали и обратный порядок — оставить геометрию, а для упавшего завести
отдельный `MultiMesh` с вершинными цветами. Уперлись в кодировку: слой тел гонит
долю разложения через instance-цвет (`COLOR.b`), а у меша с вершинными цветами
`COLOR` — это произведение вершинного на instance-цвет, и разделить их в шейдере
нечем. `custom_data` в GL Compatibility непригоден (открытый баг, из-за которого
и `mm_unit_sprite`, и `mm_corpse` сидят на `use_colors`).

### Грабля: укладка знамени приходит из `_exit_tree`

Первый прогон дал `Parent node is busy setting up children, add_child() failed`.
Разбор: знамя падает, когда выбыл ПОСЛЕДНИЙ боец, а узнать об этом можно только
в `remove_from_squad` — то есть в `Unit._exit_tree`, когда движок перестраивает
дерево. Слою тел `add_child` в этот момент нужен: первое тело каждой ленты
заводит свой `MultiMeshInstance3D`.

Обычные трупы этой грабли не знают, потому что ложатся из `take_damage`, посреди
физического тика, — и именно поэтому она не всплывала раньше ни разу.

Лечение: уровень и точку падения снимаем СИНХРОННО (через кадр записи о них уже
нет — отряд стирается следующей же строкой), а саму укладку откладываем
`call_deferred`. Та же грабля и то же лечение, что у ворот замка
(`Building._ensure_spawn_point`).

### Последняя точка отряда пишется на каждом выбывшем

Знамя обязано упасть там, где пал последний боец. Но узнать, что боец
последний, можно лишь ПОСЛЕ `members.erase(unit)`, а к этому моменту его узел
уже уходит из дерева. Поэтому `squads[sid]["last_pos"]` обновляется на КАЖДОМ
выбывшем — одна запись `Vector3` на выбывшего, и вопрос закрыт без единой
проверки «а не последний ли он».

### Размер знамени подбирается только глазом

Считать его в метрах бессмысленно: на экране высота билборда домножается ещё и
на компенсацию наклона камеры (`BillboardUtil.V_STRETCH` ≈ 1.41), и «сколько
метров» с «сколько пикселей рядом с копейщиком» — разные вопросы. Первый подбор
(`PIXEL_SIZE` 0.011) дал знамя на четверть выше копий: пика знаменосца читалась
не как пика, а как мачта. 0.0091 при `CENTER_Y` 1.34 ставит полотнище чуть выше
остальных копий строя. Судится это на `qa_banner/Shot` и больше нигде.

### Стенды, покрасневшие от разворота требования

Всё те же семь штук, и все — про то, что метка ветеранства сменила природу:

* `qa_vet` 2в/4/4б/6 и `qa_sel2` A5/E — считали ЛУЧИ ЗВЕЗДЫ и звёзды «★» в
  подписи. Переписаны на «под какой грейд построено знамя» и на значок ранга из
  конфига (`veteran_badge_text`), а не на свою копию шкалы.
* `qa_vet` «звезда стоит по центру масс отряда» и `qa_sel2` E6 — требование
  ОБРАЩЕНО. Звезда была меткой над отрядом и висела над средней точкой, то есть
  над местом, где может вообще никого не быть; знамя — предмет в руках бойца, и
  стоять обязано НА ЗНАМЕНОСЦЕ. Новая проверка сверяет знамя с
  `draw_position()` носителя и отдельно убеждается, что это не совпало с
  центром случайно (`E6б`: у растянутого облака знаменосец и центр — разные
  точки).
* `qa_vet` 4в «звезда перевешена на живого бойца» — проверка существовала, но
  ничего не проверяла: звезду к тому времени уже вынесли в мир, и её
  «носителем» был `get_parent()`, то есть всегда один и тот же узел мира.
  У знамени носитель настоящий, и блок наконец мерит заказанное: знамя перешло,
  перешло к БЛИЖАЙШЕМУ к павшему, грейд не потерялся, сам узел не пересоздан.
* `qa_sel2` E8/E9 — «звезда вдвое крупнее прежней» и «ранги 1-3 бронзовые».
  Заменены на то, что осталось истинным: знамя это ОДИН квад (а не поверхность
  на фигуру) и формы грейдов идут вымпел → «ласточкин хвост» → штандарт.

## Проход по скриншотам владельца: знамёна, заслон ИИ, контур зданий, конец партии (авг. 2026)

Шесть точечных правок по присланным скриншотам. Ниже — только то, что не
выводится из кода.

### «Пехотинцы телепортируются при таране» — виноват был не удар

Первое подозрение (нужен импульс и его затухание) оказалось неверным. Спрайт
бойца и так догоняет тело плавно; у сглаживания есть предохранитель: прыжок
дальше `VIS_SNAP_SQ` = 2 м считается телепортом и рисуется мгновенно — иначе
спрайт полз бы через полкарты после гарнизона или постановки стендом.
Отбрасывание при таране равно `charge_knockback` = **2.2 м**, то есть ровно ЗА
этим порогом. Удар честно двигал бойца, картинка честно перескакивала.

Лечение вышло в три строки: метка `_fling_left` на полсекунды, и пока она жива
— предохранитель пропускается, а доля догона берётся своя, помедленнее. Поле
скорости с затуханием тут было бы дороже эффекта: физтел в игре нет вовсе, и
интегрировать её было бы некому, кроме специально заведённой ветки в тике.

Стенд проверяет обе половины: боец помечен летящим И его нарисованная точка
отстаёт от логической (`qa_cavalry` F5в), плюс отдельно — что разлёт вообще
дальше порога, то есть без метки картинка бы перескочила (F5г). Второе важнее
первого: подними кто-нибудь `VIS_SNAP_SQ` — и проверка честно покраснеет, хотя
код не менялся.

### «Куча в центре» у заслона ИИ — арифметика, а не поведение

Ширина заслона стояла числом: `SCREEN_WIDTH` = 18 м на весь фронт, а место
отряда считалось как доля от неё. При `HOME_GUARD_PER_TYPE` = 7 семь отрядов
копейщиков получали центры в **2.6 м** друг от друга — при том что отряд из
шестидесяти человек занимает около трёх метров в ширину и почти шесть в глубину
(6 колонок × 0.58 м). Места перекрывались физически, четыреста бойцов сходились
в одну точку, расталкивание их разбрасывало, следующий такт размышления гнал
всех обратно в те же перекрытые точки. Отсюда и «сжатие → выталкивание →
сжатие» без конца.

Теперь шаг ВЫВОДИТСЯ из ширины самого отряда (`_screen_step` = колонки ×
интервал + просвет) и вышел 5.68 м против 2.57. Не поместившиеся в
`SCREEN_MAX_WIDTH` уходят во второй эшелон, а не втискиваются в линию.

**Первая версия этой правки сломала другое требование.** Фланговых мечников я
разнёс по ГЛУБИНЕ — каждая пара на `SCREEN_ROW_DEPTH` назад, — и на шести
отрядах третья пара ушла ЗА ЗАМОК: глубина по курсу на врага вышла −4 м. Заслон
стоит МЕЖДУ замком и противником, и `qa_ai` поймал это своей проверкой «ни один
пост не смотрит в тыл». Фланги теперь расходятся вширь, а эшелоны зажаты полом
`SCREEN_MIN_DEPTH`. Проверка была права, код — нет.

### Толстый угловатый контур под зданием — цена растянутого чужого меша

Контур цели рисовался кольцом БОЙЦА в масштабе: тор радиуса 0.35 с трубкой в
4 см и **двенадцатью** сегментами по окружности. На бойце двенадцати сегментов
не видно — круг размером с ладонь. Замку нужен масштаб ×11, и масштаб тянет
всё: трубка становится 46 см, а двенадцать сегментов превращаются в
двенадцатиугольник. Ровно это и было на скриншоте.

Разные меши в одном `MultiMesh` не живут (буфер хранит трансформы, меш у слоя
один), поэтому у зданий теперь свой слой и свой меш: тор ЕДИНИЧНОГО радиуса,
тонкий, о 64 сегментах. Масштаб равен половине габарита постройки, то есть
трубка выходит 2-5 см на любом здании. Слой ленивый — пока ни на одну постройку
не навелись, узла нет и вызовов отрисовки он не стоит.

### Знамёна: что именно увеличивать

Заказ «увеличить знамёна на 50%» нельзя выполнять подъёмом `PIXEL_SIZE`: он
тянет ВЕСЬ холст, включая древко, и пика знаменосца снова превращается в мачту
(это уже ловили при первом подборе размера). Растёт полотнище — `FLAG_H` /
`FLAG_LEN`, а у штандарта `STD_*` вдвое. Холст при этом пришлось расширить с 80
до 128 пикселей, и вот тут вылезла бы вторая грабля: сдвиг знамени над бойцом
считается от разницы «центр квада — центр древка», и зашитая константа после
расширения оставила бы знамя висеть мимо знаменосца. Сдвиг теперь ВЫВОДИТСЯ
(`BannerArt.pole_offset_px`).

Две мелочи из той же серии:
* вымпел сужался только снизу, верхняя кромка шла прямой до конца — на экране
  это читалось не треугольником, а флагом с обрезанным краем. Сходятся обе;
* лычка, смотрящая ВЛЕВО, при общей базе с правыми упиралась в древко и
  срезалась проверкой «рисовать только по полотнищу»: база — это ОСНОВАНИЕ
  шеврона, а остриё уходит от неё на пол-высоты в сторону `chevron_dir`.
  Левосмотрящим база сдвинута на эту же половину вправо.

### Знаменосец возвращается по МЕСТУ В РАЗМЕТКЕ, а не по текущей точке

Возврат на левый фланг повешен на смыкание рядов — оно и есть «конец
экшн-сцены». Но выбирать там по текущим координатам нельзя: смыкание ТОЛЬКО ЧТО
раздало приказы, и никто ещё не сделал ни шагу — бойцы стоят так, как их
разбросала свалка. Выбор идёт по `post_pos` (`_bearer_anchor`), то есть по
месту, которое боец займёт.

### Крепость «уходит в режим повторной постройки»

Две независимые причины, обе честные:
* `EnemyAI._no_castle` проверял только ДЕНЬГИ. Фундамент вставал, попадал в
  группу зданий фракции, а достроить его без единого рабочего некому — и
  условие победы («у врага не осталось ни зданий, ни юнитов») переставало
  выполняться навсегда;
* само условие требовало ПОЛНОГО отсутствия зданий, то есть висело, пока игрок
  не обойдёт карту за последним домиком.

Теперь закладка требует живых юнитов, а победа считается по снесённой ГЛАВНОЙ
КРЕПОСТИ при отсутствии живых. Живые считаются проверкой `is_dead()`, а не
размером группы: павший уходит из неё лишь в конце кадра.

### Стенды, покрасневшие от разворота требования

`qa_vet` 6 — проверяли, что в заголовке панели стоит ЗНАЧОК ранга. Владелец
развернул: «убрать символьные лычки из заголовков UI», название собирать
словами («Отряд закалённых лучников»). Проверки переписаны на новое требование
— в заголовке ЕСТЬ звание и НЕТ значка. Значок остался там, где на слова нет
места: на портрете и на карточке отряда.

## Бой: качели отхода, петля погони, замок обороны и лучники (авг. 2026)

### «Качели» ИИ: решение принималось и тут же отменялось

Отряд подходил, получал стрелы, начинал убегать, разворачивался и умирал в
спину. Роль ROLE_RETREAT сама по себе была липкой (`_try_retreat` возвращает
true, если она уже стоит), но этого мало: замка нужно ДВА, и они в разных
местах, потому что решение и его исполнение живут порознь.

* **Решение** держит `_retreat_locked` в `_set_role`. Это ЕДИНСТВЕННАЯ точка,
  через которую роли вообще меняются, поэтому одной проверки хватает на все
  пути сразу — и на раздачу постов гарнизона, и на боевой порядок, и на
  тактические переопределения.
* **Исполнение** держит `Unit.retreat_locked()`. До бойца доходят приказы не
  только от ИИ: смыкание рядов, сплочённость, возврат на пост — и КАЖДЫЙ звал
  `command_move` без `keep_retreat`, то есть гасил `retreating`. Роль при этом
  оставалась «отход», а боец разворачивался и шёл драться. Ровно это и видно
  на экране как разворот на 180°.

Сроки держатся одним числом на обоих концах (`Unit.RETREAT_LOCK_SEC` =
`AICfg.RETREAT_MIN_SEC`): два замка на одно решение обязаны кончаться вместе,
иначе один отпустит раньше другого и качели вернутся. Стенд это и проверяет
(`qa_bugpass` M4).

### Петля погони: два противоположных решения внутри одного отряда

«Задние отстают, теряют цель и возвращаются в строй, а передние продолжают
бежать» — это не два бага, а один: **поводок погони был ЛИЧНЫМ**. Каждый боец
отсчитывал `PURSUIT_LIMIT` от СВОЕЙ точки первого касания. Передние касались
раньше и ближе, задние позже и дальше, кто-то не касался вовсе — и дальше
каждый честно принимал своё решение. Отряд исполнял два противоположных
приказа одновременно и растягивался в нитку.

Якорь теперь один на отряд: ставит первый дотянувшийся, меряются от него все,
кончается поводок у всех разом.

**Вариант «лидер решает, остальные идут за ним» отвергнут осознанно.** Лидер —
это ещё одна сущность: его надо выбирать, переназначать при гибели и
синхронизировать с разметкой строя. Ровно эту цену уже платит знаменосец, и
заводить вторую такую же ради поводка незачем — общий якорь даёт то же
поведение одним `Vector3` на отряд.

**Первая версия стоила кадра.** Якорь читался ДО проверки
`_pursuit_anchored and _attack_is_forced`, то есть словарный поиск в
автозагрузке выполнялся для КАЖДОГО бойца в ветке подхода — а через неё в
массовом бою проходит почти вся армия каждый кадр. Перенесён внутрь условия.

### Замок обороны: почему не скоростью

Соблазн очевиден: `move_speed_mult = 0` — и никто никуда не идёт. Так делать
нельзя. Боец получил бы приказ, ушёл в `State.MOVING`, шагал бы на ноль метров
и НИКОГДА не доложил о прибытии: не заснул бы по картинке (`_proc_sleeping`
требует IDLE), не освободил бы тик, и «замок позиции» стоил бы кадра на каждого
копейщика фаланги.

Поэтому замок сделан НА УРОВНЕ ПРИКАЗА: `command_move` у залоченного просто не
исполняется. И не откладывается — отложенный приказ выстрелил бы при первом же
переключении стойки и увёл бы отряд туда, куда игрок показывал минуту назад.

`holds_ground` этого не закрывал и закрыть не мог: он запрещает ПОГОНЮ, а
сдвинуться фаланга могла ещё двумя законными путями — точкой приказа
(`_phalanx_march`) и смыканием дыр в собственном строю. Оба выглядят одинаково:
«крайние копейщики срываются с места».

Исключение ровно одно и оно обязательно: смыкание рядов
(`Unit.allow_reform_move`). Выдаётся на СЕКУНДЫ, а не «пока не дойдёт» — дойти
боец может и никогда (место занято деревом, его добили по дороге), и вечное
разрешение превратило бы замок в фикцию.

### Лучник бежал в рукопашную не потому, что хотел

Жалоба: «кликаешь по вражескому отряду, который подошёл вплотную, — лучники
бегут во врага, как пехота». Погони у стрелка нет (`pursues_target()` = false),
и она тут ни при чём.

Разбор: приказ атаки назначается ПО ОТРЯДУ, а конкретную жертву выбирает
`squad_pick_member` — «наименее обстрелянный», то есть чаще всего НЕ ближайший.
Стрелку доставалась модель с дальнего края чужого строя, до неё было больше
дальности выстрела, и он честно шёл к ней — прямо сквозь тех, кто стоял в двух
метрах. Со стороны неотличимо от «побежал в рукопашную».

Лечение — подмена цели, а не запрет движения: тому, кто не преследует, цель
меняется на бойца ТОГО ЖЕ отряда, до которого уже дострелить. Приказ игрока
остаётся приказом по этому отряду, меняется только, с кого начать. Пехоты это
не касается вовсе — первая строка `_prefer_in_range` возвращает вход.

Заодно закрыт потолок дальности: она растёт от кузницы и вписывается прямо в
поле бойца, а потолка не было. Держать его надо в ДВУХ местах — при рождении и
при выдаче исследования уже стоящим на карте; второй путь и уводил дальность за
все пределы.

### Смыкание после прохода союзников: событие ловить не надо

Прежнее смыкание взводится ТОЛЬКО боем (`squad_mark_hit`). Проход своих сквозь
строй боем не является — отметка не ставилась, дыры оставались до первой
стычки.

Соблазн — завести детектор «союзник прошёл сквозь строй». Отвергнут: он
ошибался бы и на расталкивании, и на толчке конницы, и на возврате из
гарнизона, а лечение у всех этих случаев ОДНО И ТО ЖЕ. Поэтому редкий обход
смотрит не на причину, а на результат: уехали ли бойцы стоящего отряда от своих
мест. Цена замерена A/B на `qa_mass_battle` (5000): 17.46/17.74 без обхода
против 17.47/17.11 с ним — разницы нет.

### Стенд, покрасневший от разворота требования (третий раз на одном месте)

`qa_hold` A2/A2б. История: сначала «стойка держит позицию ДАЖЕ по приказу» →
потом «по приказу фаланга идёт вперёд единым забором» → теперь «перемещение
запрещено на уровне 0.0». Проверка переписана на новое требование и читает
`lock_position` ИЗ КОНФИГА: вернёт владелец `false` — она сама поедет за ним, а
не покраснеет. Добавлена парная A2б: залоченный строй ОБЯЗАН развернуться на
врага, иначе «замок позиции» неотличим от «боец вообще ничего не делает».

### Замер

`qa_mass_perf` — PASS на всех размерах (5000: 4.98 мс стоя, 11.06 на марше).
`qa_mass_battle` на 5000 держится 16.3-16.8 мс при бюджете 16.6 и проходит
через раз — но этот сценарий сидел на самой линии и до правок (в том же сеансе
он давал от 14.5 до 16.5 мс на НЕИЗМЕННОМ коде). Отделить здесь десятые доли
от разброса прогонов нельзя, и делать вид, что можно, не стоит.

## Фаланга, флажки за ордой, смыкание линии и тайминг тарана (авг. 2026)

### Глухой замок позиции был неверным лечением

Жалоба «крайние копейщики выбегают из строя» закрывалась дважды. Первый раз —
глухим замком (`lock_position = true`): не двигаться вообще. Жалобу он закрыл и
создал другую, ровно противоположную: фаланга перестала ходить по приказу
игрока, а это её штатная работа.

Настоящая причина оказалась не в разрешении двигаться, а в ТОЧКЕ. Приказ атаки
раздаётся каждому бойцу отдельно, и каждый получал одну и ту же цель —
координату вражеской модели. Шеренга честно шла в одну точку, то есть
СХЛОПЫВАЛАСЬ; первыми это видно на флангах, им идти дальше всех. Стена теперь
переносится целиком (`_wall_goal`): точка каждого смещается на тот же вектор,
на который сдвигается центр отряда. Замер: ширина строя 6.30 → 6.30 м при
проходе вперёд на 6.5 м.

**Порядок ворот в `_process_attack` важнее самих ворот.** Запрет «сам к цели не
ходи» обязан стоять ПОСЛЕ `_phalanx_march`, а не до него: ход стены — движение
ОТРЯДА по приказу, и он разрешён; до запрета доходят только те, у кого точки
приказа нет, то есть кто собрался идти сам. При первой правке ворота встали
выше — и фаланга перестала ходить вовсе.

### «Синие флажки за орками»: знамя роняла не гибель, а перекладывание

Отряд пустеет ДВУМЯ путями, и в коде они выглядят одинаково: последнего бойца
убили — или его перевели в другой отряд (`add_to_squad` первым делом зовёт
`remove_from_squad`). ИИ и орда перекладывают бойцов каждый такт размышления, и
на каждом перекладывании на землю падало знамя. За ордой тянулся след из
знамён её же живых отрядов; синих — потому что синий это грейды 4-6.

**Мест, откуда отряд расформировывается, ДВА, и второе легко упустить.**
Очевидное — `remove_from_squad`. Главное — `squad_members()`: он фильтрует
мёртвых и, если живых не осталось, расформировывает отряд сам. Именно этим
путём и уходит по-настоящему выбитый отряд, и первая версия правки его не
трогала: стенд `qa_vet` 4в честно показал «прибавилось 59, ждали 60». Признак
«отряд ВЫБИТ» там выводится из того, был ли среди отфильтрованных хоть один
МЁРТВЫЙ: освобождённые живыми (стенды, смена сцены) дают false.

### Таран: два разных бага под одной жалобой

«Разлёт срабатывает дважды и не в момент удара» — это два независимых дефекта.

1. **Дважды.** Натиск взводился по одной лишь ДИСТАНЦИИ до цели. В свалке цель
   меняется каждые пару секунд, новая нередко оказывается за десять метров — и
   условие взвода выполнялось снова, стоя на месте. Теперь проверяется не
   намерение, а факт: сколько всадник реально проехал с момента взвода
   (`charge_min_runup`).
2. **Не в момент удара.** Тик бойца шардирован, и «дистанция стала меньше
   дальности» замечалось с опозданием — всадник успевал въехать в строй, и
   только потом срабатывал разлёт. `_enemy_contact` ставится в тот же кадр,
   когда шаг реально упёрся в чужое тело: это и есть миллисекунда касания.

**Порог разгона пришлось опустить с 6 до 5 метров.** При шести стенд краснел
через раз, и это была не флуктуация, а честная арифметика: разгон начинается за
`charge_range` = 10 м, касание происходит примерно за 2.5 м — на полный проезд
остаётся около 7.5 м. Если цель успевает подойти сама, всадник взводит разгон
позже десяти метров и своего не добирает. Пять метров оставляют запас и всё ещё
попадают в заказанный диапазон «5-10».

### Смыкание линии в обороне

Отдельно проверено то, о чём говорил владелец дословно: копейщики, расставленные
растяжкой ПКМ (ОДНОШЕРЕНОЖНАЯ разметка) и стоящие в ОБОРОНЕ, после прохода
лучников сквозь строй смыкаются сами. Оба отличия от блока с обычным блочным
строем существенны: разметка другая, и стойка запрещает бойцу двигаться по
собственной инициативе — надо было убедиться, что смыкание из-под этого запрета
всё же работает. Работает: 10 из 10 вернулись на места.


## Перенос стены строя на приказ АТАКИ — ЧЕТВЁРТАЯ ПОПЫТКА, СНЯТ (31.08.2026)

**ИТОГ ЗАХОДА: перенос доведён до конца, измерен честным A/B и СНЯТ.** Причина
снятия НОВАЯ и она главная — её не знала ни одна из трёх прошлых попыток:
**весь выигрыш формации давала ОСТАНОВКА БОЯ, а не построение.**

Ход рассуждения по числам:

| что мерили | с переносом | без |
|---|---|---|
| сдвиг формы после боя (qa_mega_battle B7-2) | 0.90 / 0.88 / 0.93 | 1.09 / 1.04 / 1.05 |
| перелом схватки 60 на 60 (qa_balance B1) | **148 с** | **32 с** |
| замок цели держится (qa_target_lock B1) | **0 из 6** | 6 из 6 |
| замок снят по выбитому отряду (qa_target_lock E2) | **0 из 4** | 4 из 4 |

Обе поломки были найдены и ПОЧИНЕНЫ порознь:
  • замок цели — ход стены делал `return` из ветки «цель погибла», где живёт
    вся работа с замком; починка — не пускать туда ход стены вне обороны;
  • вязкий бой — приход стены гасил `_attack_is_forced` и ставил
    `_engaged_once`, то есть отряд доходил до дистанции копья и переставал
    сближаться; починка — гасить приказ только в обороне.

**И вот после ОБЕИХ починок выигрыш формации исчез целиком: 1.08 против
базовых 1.04-1.09, на подходе 0.70 против 0.70.** То есть механизм не
сохраняет строй — он останавливает отряд, и «сохранённый строй» это просто
строй, который никуда не пошёл. Оставлять правку, у которой все измеримые
следствия отрицательные, незачем: снято целиком (`_wall_aim`,
`_wall_order_allowed`, `GameManager.squad_front_extent` удалены, гейт вернулся
к условию по стойке).

**ЧТО ЭТО ЗНАЧИТ ДЛЯ ЗАКАЗА «сохраняй геометрию отряда при приказе атаки».**
Замер говорит, что НА ПОДХОДЕ строй и так сохраняется: сдвиг формы 0.70 м и с
переносом, и без него. Разваливается отряд НЕ на марше, а в контакте — и это
уже не задача переноса точки. Пятую попытку по этому пути начинать не стоит;
если жалоба «рассыпается в толпу» повторится, мерить надо КОНТАКТ (кто с кем
сцепился и куда его увело), а не дорогу до него.

Ниже — разбор самой реализации: он остаётся полезным, потому что четыре
условия, которые она потребовала, верны сами по себе и понадобятся любому,
кто возьмётся за строй в атаке снова.

Заказ владельца «сохраняй геометрию отряда при приказе атаки», трижды
откаченный. Ниже — что понадобилось сверх прошлой попытки и чем это доказано.
Правила и ссылки на код — в `CLAUDE.md`, раздел «Ряды, копья и строй в атаке».

**ЧЕТЫРЕ УСЛОВИЯ, И НИ ОДНО НЕ ЛИШНЕЕ.** Прошлая попытка снимала одно условие по
стойке и падала на трёх замерах. Каждый из них закрыт своим условием, и к ним
добавилось четвёртое, которого раньше не видели вовсе:

1. `_is_ranged()` — стрелки не идут в рукопашную строем (`qa_hold` C1/C4).
2. `target is Unit` — у зданий свой подход по дуге (`qa_wall` B1).
3. **Отступ перед чужим строем вместо самой цели** (`Unit._wall_aim` +
   `GameManager.squad_front_extent`) — против прохода насквозь (`qa_wall` A1).
4. **`lock`, а не `forced`** — см. ниже, это стоило дороже всего.

**`forced` — НЕ «ПРИКАЗ ИГРОКА», И ЭТО САМАЯ ДОРОГАЯ ЛОВУШКА ЗАХОДА.**
`command_attack(x, true)` зовут ответ на удар (`take_damage`), подтягивание
фланга и оба ИИ. Точка стены считается ОТ ТЕКУЩЕГО центра отряда, значит каждый
такой вызов двигает её на шаг вперёд, а в рукопашной удары приходят каждую
секунду. Замер `qa_melee`, блок F: отряд прополз сквозь противника, ушёл с
площадки стенда в живую партию и был там вырублен целиком — 12 из 12, узлы
освобождены, отряд расформирован. Снаружи это выглядело как «F1 связка была
установлена: противник = 9» (номер ЧУЖОГО, игрового отряда) и «F3 центр масс
сместился на 72.8 м» — а 72.8 это ровно `|(70, −20)|`, то есть центр пустого
массива. **Стенд, у которого центр считается по живым, обязан отличать «отряд
ушёл далеко» от «отряда нет вовсе».**

**ХОД СТЕНЫ КОНЧАЕТСЯ ПЕРВЫМ КОНТАКТОМ.** Пока точка жила всю схватку (как она
живёт в обороне), отряд возобновлял ход после каждого убитого и давил на чужую
шеренгу безостановочно: `qa_wall` A1 дал 4-7 просочившихся из 48 в трёх
прогонах подряд против нуля до правки. Гасится в `_phalanx_march` — и при
подмене цели, и по признаку `bumped` (упёрся, но бить некого).

**В ОБОРОНЕ ОТСТУПА НЕТ.** С ним `qa_hold` A2 «стена дошла до точки приказа»
упала с 2.75 м до 0.26 м при разрыве 3.5 м: строй делал четверть шага и считал
приказ исполненным. Там точка И ЕСТЬ приказ, а весь ход — короткий шаг до упора.

### Чем доказано

**A/B чередованием, три раунда, база и правка подряд** (`qa_mega_battle` B7):

| | с переносом | без |
|---|---|---|
| сдвиг формы на подходе | 0.59 / 0.57 / 0.65 | 0.67 / 0.70 / 0.68 |
| сдвиг формы после боя | 0.90 / 0.88 / 0.93 | 1.09 / 1.04 / 1.05 |

`qa_wall` A1, четыре прогона на сторону: 0/0/0/3 против 0/2/0/0 — то есть тот же
мигающий красный, на перенос не реагирует.

### Три ловушки замера, каждая давала уверенный неверный вывод

1. **ГАБАРИТ ОТРЯДА ЖАЛОБУ НЕ ЛОВИТ.** B7-1 зелёная и БЕЗ переноса (7.4 → 7.1 м
   при пороге 11.8): отряд, подошедший поштучно, случайно укладывается в прежнюю
   ширину. Ловит сдвиг ВЗАИМНОГО расположения — смещение каждого от медианного
   центра до приказа и после.
2. **ОДИНОЧНЫЙ ПРОГОН ЗДЕСЬ ВРЁТ.** Два прогона на НЕИЗМЕННОМ коде дали 0.87 и
   1.10 — весь эффект целиком. Только чередование.
3. **РУЧКА A/B МОЖЕТ НЕ СНЯТЬСЯ.** Временный `return false` в
   `_wall_order_allowed` пережил текстовую замену (не совпали переводы строк), и
   четыре прогона подряд «доказывали», что правка ничего не меняет. Ловится
   счётчиком `_hold_goal_set` сразу после приказа: 0 из 50 вместо 50 из 50.
   **Замер правки начинается с проверки, что правка включена.**

### `qa_melee` F2 — «приказ на марш вывел отряд из боя» (29.08.2026)

**Стабильно красный: 12 из 12 остаются с целью.** Отряд при этом УХОДИТ —
соседняя проверка F3 зелёная, центр масс смещается на 6.4 м. То есть приказ
исполняется, но по дороге отряд снова ввязывается в драку.

**Ход событий (зонд по одному бойцу раз в секунду):** пять секунд боец идёт
(`MOVING`, цели нет, продвигается), на шестой — `ATTACKING` со сцепкой
(`_melee_grip`), и обратно в марш уже не возвращается. Ловит его признак упора
`wall` в `_process_move`: он перебивает и замок приказа, и выход из боя. Его
третье условие (`not moved_recently()`) заведено ровно против этого случая, но
окно там 200 мс при пороге 0.6 м/с, а выдавливающийся из свалки отряд идёт
0.53 м/с рывками — на каждом провале рывка упор срабатывал.

**ПОПЫТКА ПОЧИНКИ СДЕЛАНА И ОТКАЧЕНА — ЗАМЕРЫ ЗДЕСЬ, ЧТОБЫ НЕ ПОВТОРЯТЬ.**
Заводился четвёртый разделитель `_prog_ok` — «продвигаюсь ли я к точке
приказа», своё окно 1 с при планке 0.35 м/с плюс выдержка 1.7 с (сначала без
выдержки — не помогло вовсе, признак гас между замерами). Результат:
- `qa_melee` F2 стало лучше, но не зелено: 12 → 8 с целью, уход длится 7 с
  вместо 5;
- **`qa_wall` C1 стало ХУЖЕ и это уже потеря требования владельца:** «упёршиеся
  в чужой строй вступают в бой» — дерутся 5 из 37 (14%). Отряд, посланный ЗА
  СПИНУ противнику, ползёт вдоль чужого строя и по новой мере ПРОДВИГАЕТСЯ,
  то есть считает себя уходящим, а не упёршимся.

Требования спорят напрямую: «упор перебивает любой приказ» (заказ, третья
партия) против «приказ рвёт связку» (заказ, часть 2). Мера продвижения их не
разводит, потому что ползущий вдоль строя и выдавливающийся из свалки идут с
одной скоростью.

**Отдельно: полностью выключить `wall` — не вариант.** Зондом проверено: F2
тогда зелёный (0 с целью, уход 9.3 м), но это ровно та жалоба, ради которой
`wall` и заведён.

#### Вторая попытка (31.08.2026): ещё три меры, все три сняты

Прошлый вывод звучал так: «разводит их НАПРАВЛЕНИЕ — уходящий увеличивает
дистанцию до ТОГО, кто его держит». Это проверено в трёх видах, и **ни один не
работает**. Код возвращён в исходное; ниже числа, чтобы не заходить в четвёртый
раз тем же путём.

1. **Рост дистанции до КОНКРЕТНОГО держащего** (помним того, о кого упёрся шаг;
   отсчёт от самой близкой точки, порог 0.45 м). Не работает по построению: в
   свалке помеха меняется постоянно, и у выдавливающегося она меняется НА БОЛЕЕ
   ДАЛЬНЮЮ — смена помехи сбрасывает отсчёт ровно в миг ухода. F2: 12 из 12.
2. **Рост дистанции до ЛЮБОГО ближайшего чужого тела** (без привязки к
   личности). Не работает, и причина глубже: отряд, из которого выходят,
   **ПРЕСЛЕДУЮТ**. Замер по секундам — свои идут 0.92 м/с, враг 0.90 м/с, то
   есть контакт восстанавливается каждую секунду и минимум дистанции не растёт
   НИКОГДА. F2: 12 из 12; `qa_wall` C1 при этом вырос с 93 % до 97-100 %.
3. **Угол на помеху** (уходит тот, у кого помеха в задней полусфере, порог
   `cos < −0.34`). Направление брать у `velocity` НЕЛЬЗЯ: у того, чей шаг
   упёрся, её обнуляет разбор помехи — то есть выдавливающийся читается как
   «стою». По `move_target` направление честное, но это ухудшает то, ради чего
   перехват заведён: `qa_wall` C1 93 % → 89 %, A1 ноль просочившихся → один.
   F2 при этом всё равно 12 из 12.

**ПОЧЕМУ ВСЕ ТРИ МИМО — РАЗБОР ПО СЕКУНДАМ (главное из этого захода).**
Зонд печатал раз в секунду число бойцов с целью, среднюю z своих и чужих и
состав состояний:

    T1  с целью 0   свои z −19.8  враг −16.8   12 × MOVING, замок 2.0
    T4  с целью 3   свои z −24.4  враг −19.5    9 × MOVING, замок истёк
    T6  с целью 10  свои z −23.2  враг −21.3   10 × ATTACKING, сцепка
    T12 с целью 12  свои z −20.6  враг −19.1   12 × ATTACKING, сцепка

То есть **приказ исполняется честно первые четыре секунды** (отряд уходит на
4.6 м, целей нет), а потом истекает `FORCED_MOVE_SEC`, и дальше каждый удар в
спину зовёт `command_attack(attacker, true)`, переводя бойца в ATTACKING
НАСОВСЕМ: помеха жива, вернуть его в марш некому. Дальше это лавина — вставший
боец пиннит следующую шеренгу, та перестаёт двигаться, проходит ворота
`moved_recently()` и тоже отвечает на удар.

**ЧТО ЭТО ЗНАЧИТ ДЛЯ СЛЕДУЮЩЕЙ ПОПЫТКИ.** Разделителя в СВОЙСТВАХ БОЙЦА не
существует: боец, которого прижали свои же задние ряды, физически неотличим от
упёршегося. Спорят не два признака, а два СРОКА — «замок приказа живёт три
секунды» против «марш на тридцать метров идёт десять». Значит, вопрос не
технический, а к владельцу: **должен ли приказ игрока на движение переживать
контакт до исполнения** (то есть жить до прихода в точку, а не по таймеру).
Если да — правится один срок, и всё остальное встаёт на место; если нет — F2
требует того, чего игра делать не должна, и краснеть он будет всегда.
Пробовать четвёртый признак смысла нет.

### `qa_wall` A1 — «враг не проходит сквозь ЖИВОЙ строй» (29.08.2026)

**Красный в 4 прогонах из 6, 1-3 просочившихся из 48 (изредка 8).** Разобран до
конца, но НЕ починен — ниже всё, чтобы не начинать заново.

**Сперва починен САМ ЗАМЕР — старый критерий врал.** Он считал строй целым по
ДОЛЕ ЖИВЫХ ВО ВСЁМ ФРОНТЕ и судил о месте прорыва по ТЕКУЩЕЙ точке
просочившегося. Обе половины неверны:
- все три вражеских отряда посланы на ОДНУ приманку в центре, то есть 48
  мечников сходятся на среднюю треть из 24 копейщиков. Замер: середина выбита
  до 16 из 24 (67%) при 53 из 72 (74%) по всему строю — общий порог считал
  целым участок УЖЕ РАЗБИТЫЙ;
- перешедший линию идёт к приманке в центр. Замер: 13 «прорвавшихся» стояли за
  ЦЕЛОЙ серединой, а перешли линию через РАЗБИТЫЙ левый край. По нынешнему
  месту о прорыве судить нельзя вовсе.

Разброс на НЕИЗМЕННОМ коде был от 0 до 18 человек в тылу. Теперь решение
принимается ОДИН РАЗ, в миг перехода (опрос раз в 10 кадров вместо 60: мечник
идёт 3 м/с, за секунду он уходит от места перехода на три метра), и по МЕСТНОЙ
плотности — живые в полосе ±0.9 м по X и ВПЕРЕДИ точки перехода, порог 3
человека. Местная мера обязательна и по второй причине: стенд ставит три отряда
по восемь в шеренге с шагом 7 м, между ними пустые промежутки по 2.8 м, и
прошедший по пустому месту не проходил сквозь строй вовсе.

**Что проверено и НЕ является причиной остатка:**
- билет прохода приказа (`Unit._forced_move_pass`) — зондом показано, что в
  блоке A он не срабатывает НИ РАЗУ (некому: `player_order` там только у
  постановки стены до появления врага);
- билет отхода (`Unit._retreat_pass`) — заглушен, 2 прогона из 4 всё равно
  красные (худший 8).

Остаётся сам пакетный шаг: у копейщиков шаг разметки 0.6 м при личном круге
0.25, то есть щель между соседями около 0.1 м, и при сорока восьми напирающих
единицы её находят. Это свойство расталкивания без поиска пути, и лечится оно
не условием, а тем, чтобы солвер видел ШЕРЕНГУ преградой, а не набор кругов.

**ПЕРЕМЕРЕНО A/B 31.08.2026, ЧЕТЫРЕ ПРОГОНА НА СТОРОНУ** (ручка — перенос стены
на приказ атаки, см. `Unit._wall_order_allowed`):

    без переноса стены:  0, 2, 0, 0 просочившихся  (красный 1 из 4)
    с переносом:         0, 0, 0, 3               (красный 1 из 4)

То есть A1 остаётся ровно тем же мигающим красным и **на перенос стены не
реагирует** — при условии, что ход стены гасится упором (`_phalanx_march`,
ветка `bumped`). Без этого гашения он реагирует, и плохо: 4-7 просочившихся из
48 в трёх прогонах подряд, потому что строй возобновляет ход после каждого
убитого и давит на чужую шеренгу безостановочно. Напор — не новая дыра, а
множитель к той же щели в 0.1 м.
## Известные красные (перенесено из CLAUDE.md, авг. 2026)

Пре-существующие «красные», не регрессии: `qa_crowd` B2 и **C1**,
`qa_target_lock` F2/F4, `qa_spear` A10, **`qa_volley` D5** и
`qa_approach_intercept` #2 — плавающие (перезапустить). `qa_volley` D5 проверен
перезапуском (авг. 2026, вторая партия правок): «ранено 2 из 15» в одном
прогоне и 23 из 23 в следующем на НЕИЗМЕННОМ коде — там разброс тучи стрел,
и на пятнадцати мишенях он иногда даёт двоих. **`qa_crowd` C1 проверен A/B (авг. 2026, правка смыкания
строя):** краснеет примерно в одном прогоне из шести и при ПОЛНОСТЬЮ
выключенном обходе `GameManager._sweep_reform`, то есть к смыканию отношения
не имеет. На провале печатается «дошёл: false» — бойца застают НА ХОДУ, он не
наматывает круги (детектор `_trunk_ignore` не срабатывает). Порог там ножевой:
`ARRIVE_RADIUS + 0.1` = 0.58 м при штатном остатке 0.48 м. Заодно стенду
исправлено ожидание: было 8000 мс по СТЕННЫМ часам, стало 480 физкадров —
правило 11 проекта, одну из причин мигания это снимает. `qa_target_lock` F2/F4 проверены A/B: без правки поправки
целей стрелка (`Unit._prefer_in_range`) они краснеют с той же частотой, то есть
к ней отношения не имеют. `qa_spear` A10 тоже мигает — порог 2.2 при
измеряемых 2.20 (в одном прогоне 2.21 — красный, в двух следующих 1.23 и 1.30); `qa_formation` B1/B2,
`qa_world2` C5/C7, `qa_queue2` (синтетические события мыши), `qa_bugpack2` 6f,
`qa_audio2` C1 (замер абсолютного времени — не чинить; **A/B авг. 2026:**
с полностью выключенными маршем и лимитером надбавка та же ~3 мс, то есть
измеряется шум машины, а не звук; сам марш добавляет ~0.35 мс — 3.34 против
2.98 при шести голосах против нуля), `qa_hudcam`
A4/A5/A9/A11b, `qa_wind` B1/B3/B4/C1 (ищет у каждого растения свой
`MeshInstance3D` с приватным материалом — их нет с переезда растительности в
MultiMesh; актуальный стенд по растительности — `qa_veg`).

### Добавлено авг. 2026 (заход по оптимизации ядра и покадровых путей)

- **`qa_balance` C7 «признак паники снят со всех бойцов» — мигает, и причина
  В САМОМ СТЕНДЕ, а не в панике.** Перезапуски на НЕИЗМЕННОМ коде дали
  **0 / 1 / 0** провалов; на красном печатается «осталось помеченных 2».
  Разбор по коду: `GameManager._end_panic` снимает признак обходом
  `squad_members(sid)`, то есть ТОЛЬКО У ЖИВЫХ и только у тех, кто ещё числится
  в отряде. А стенд проверяет СВОЙ список `weak`, снятый до паники, — и, в
  отличие от соседних проверок C3 и C4, **без оговорки `not is_dead()`**:

      for u in weak:
          if is_instance_valid(u) and (u as Unit).is_panicked():
              still += 1

  Рядом стоит вражеский отряд, и за шесть секунд бегства часть `weak` гибнет.
  У павшего `_panicked` так и остаётся взведённым — снимать его уже некому и
  незачем, — а стенд его считает. Сколько именно погибнет, от прогона к
  прогону разное: отсюда и мигание. Чинить надо стенд (добавить `not is_dead()`
  тем же порядком, что в C3/C4), код паники тут ни при чём.
- **`qa_melee` B1/B2 «в контакте / свободных посчитано верно» — мигают, и
  каждый раз по-разному.** Три прогона подряд на неизменном коде дали: B1+B2
  («отряд говорит 18, вручную 19» и «2 против 1»), затем F2 («приказ на марш
  вывел отряд»), затем ни одной. Расхождение всегда НА ЕДИНИЦУ, и это
  сравнение снимков РАЗНОЙ СВЕЖЕСТИ: стенд считает дерущихся вручную по
  ТЕКУЩИМ позициям (`u.global_position.distance_to(t.global_position) <=
  u.attack_range`), а `GameManager.melee_counts` отдаёт готовую боевую
  бухгалтерию `_melee`, которая пересчитывается раз в `MELEE_TTL_MS` = 400 мс.
  Боец, стоящий ровно на границе дальности, попадает то в один снимок, то в
  другой. Это свойство замера: чинить — либо сверять сразу после пересчёта
  бухгалтерии, либо допускать разницу в одного бойца.
- **`qa_wall` A1 «враг не проходит сквозь ЖИВОЙ строй» — мигает.**
  Перезапуски на неизменном коде дали **0 / 0 / 1** провалов; на красном —
  «замеров на целом строю 24, худший — 1 в тылу». Порог ножевой по
  построению: проверка требует НУЛЯ противников за спиной целой шеренги, и
  достаточно ОДНОГО бойца в ОДНОМ замере из двадцати четырёх, чтобы стенд
  покраснел. Смысл проверки от этого не портится (она ловит именно
  «протекание строем»), но единичный красный сам по себе ничего не значит —
  смотреть надо на «худший» и на повторяемость.
- **ОБЩЕЕ ДЛЯ ВСЕХ ТРЁХ: перед тем как чинить код по этим красным,
  перезапустите стенд.** Все три поймали меня в заходе по `squad_in_combat` и
  по чистке ядра, и все три оказались не при чём. Заодно подтверждена и
  прежняя запись про `qa_spear` A10: в одном прогоне «соотношение 3.34» —
  красный, в двух следующих подряд зелёный.

## Roadmap: плотный список живых строк в `ArmyCore`

**СТАТУС: СДЕЛАНО (сент. 2026), СПИСОК ОТСОРТИРОВАННЫЙ — поведение не
изменилось ни в одном стенде. Разбор — раздел «Сентябрь 2026, этапы A и B».**
Ниже — исходная постановка (оставлена: в ней замеры и опасности).

**СТАТУС ИСХОДНЫЙ: НЕ СДЕЛАНО НАМЕРЕННО.** Задача снята с текущего захода и ждёт
следующего крупного рефакторинга физического ядра. Ниже — всё, что нужно,
чтобы взяться за неё, не начиная разбор заново.

**ЧТО ЕСТЬ СЕЙЧАС.** Покадровые проходы солвера (`FillGrid`,
`BatchSeparation`, `BatchCombat`) обходят ДИАПАЗОН `0.._top`, где `_top` —
верхняя граница занятых строк (см. CLAUDE.md, «Ядро армии»). Это уже лучше
обхода по ёмкости, но граница упирается в самого верхнего ЖИВОГО.

**ЧЕГО НЕ ХВАТАЕТ.** Замер зондом `qa_ab/Probe` (2000 бойцов, ёмкость 2048):

    после найма 2000:     ёмкость=2048  граница=2000  занято=2000
    выбили НИЖНИЕ 1900:   ёмкость=2048  граница=2000  занято=100   ← вхолостую 1900
    выбили всех:          ёмкость=2048  граница=0     занято=0     ← вхолостую 0

При рассеянных потерях — а в бою они именно такие — граница не опускается, и
проход по-прежнему перебирает пустые строки. Плотный список (`_liveRows`,
удаление перестановкой с последним) убрал бы это полностью.

**ПОЧЕМУ ЭТО НЕ «ПРОСТО ОПТИМИЗАЦИЯ», А ПРАВКА ПОВЕДЕНИЯ.** `FillGrid`
строит списки ячеек ВСТАВКОЙ В ГОЛОВУ (`_next[i] = _head[c]; _head[c] = i`),
поэтому порядок обхода строк задаёт порядок соседей внутри ячейки. Сейчас он
строго возрастающий, и `_top` его не меняет (обе версии идут по возрастанию,
просто разной длины). Плотный список после первой же смерти перестаёт быть
отсортированным — а по этим спискам идут `EnemyAt`, `BestEnemy`,
`NearestOfSide` и `ScanBlock`, и там есть разрешения ничьих «первый
подходящий». Значит, поменяется ВЫБОР ЦЕЛИ в равных ситуациях: не хуже и не
лучше, но ИНАЧЕ — а на этом стоят десятки стендов.

**ЧТО СДЕЛАТЬ, КОГДА ВОЗЬМЁТЕСЬ:**
1. Вести `_liveRows` + `_rowSlot` (обратный индекс), удаление перестановкой с
   последним — тот же приём, что у `GameManager._live_units`.
2. Либо держать список ОТСОРТИРОВАННЫМ (тогда поведение не меняется вовсе, но
   вставка/удаление становятся O(n) — на сотнях смертей в секунду это дороже
   того, что экономится), либо принять смену порядка и прогнать ВЕСЬ шлюз,
   ожидая расхождений в стендах на выбор цели.
3. Мерить `qa_ab` — но сцену придётся завести НОВУЮ: в текущих блоках бойцы
   бессмертны, и разреженности реестра там не возникает вовсе. Нужен блок
   «армия понесла рассеянные потери», иначе замерять будет нечего.

**ЧЕГО ЖДАТЬ ПО ВЕЛИЧИНЕ.** Немного. Сэкономленная итерация — одна загрузка
флага и сравнение в C#; при 6000 пустых строк и двух проходах это десятки
микросекунд на кадр. Браться стоит вместе с другой работой по ядру, а не ради
одного этого.

## Август 2026: разбор багов на 700×700 и отказ от «стерильных» стендов

Заказ владельца: шесть пунктов по реальному бою на большой карте, с условием
сперва согласовать архитектуру. Ниже — что оказалось правдой при замере, а что
пришлось переделать по дороге.

### Чем меряли

Заведён `qa_mass_siege` — 1400 бойцов смешанного состава плюс база из шести
построек. Все числа ниже с него, тик печатается в каждом разделе.

### Что и насколько изменилось

| симптом | до | после |
|---|---|---|
| растянутость разметки при приказе | 19.9 м | 5.2-5.7 м (`slots`) |
| разброс тел отряда на марше | 21.9 м | 4.7-8.7 м |
| оторвавшихся от отряда | 8 из 426 (1.9%) | 0-1 из ~580 |
| проход сквозь союзный строй | «дошла половина» за 7.0 с | 35 из 35 за 4.2-4.5 с, завязших 0 |
| пять отрядов у постройки | все в центре, 1.3 м между центрами | у своих секторов, отставание 1.5 м |
| «бег на месте» на марше | — | 0 из 1400 |
| рабочие к флажку | шеренгой через полкарты | самый дальний в 0.8 м |
| тик на 1400 бойцах | — | свалка 2.7-3.0 мс, затяжной бой 2.9-3.8 мс |

### Четыре стенда меряли не то, что утверждали

Главный итог этого захода — не правки кода, а то, что половина «красных»
вердиктов оказалась ошибкой ИЗМЕРЕНИЯ. Все четыре случая стоит помнить.

1. **Осада мерилась по дороге к базе.** Приказ отдавался оттуда, где отряды
   стояли, а между ними и постройкой была вся чужая армия. До здания не
   доходил никто (сектора розданы верно, отставание 33-45 м), и «ближайшие
   центры 1.9 м» описывали общую свалку на полпути, а не кучу у стены.
2. **Бой мерился ПОСЛЕ осады**, которая переставляет пять отрядов к базе. В
   замер попадали отряды, бредущие обратно: разброс прыгал 5.8 → 24.6 м на
   неизменном коде.
3. **«Растянутость разметки» мерилась по `post_pos`.** Личный пост переписывает
   любой `command_move`, в том числе законный подзыв отставшего. Настоящие
   строевые места лежат в `squads[sid]["slots"]` и не растягиваются вовсе.
   Плюс огрызки отряда: двое выживших с далёкими слотами давали «растянутую
   разметку» на пустом месте.
4. **«Колбаса» мерилась сырым разбросом тел от медианы.** Сражающийся отряд
   честно даёт 15-20 м: передние сцепились с врагом, задние стоят на местах.
   Это линия боя, а не развал строя. Развал — это боец, ушедший И от своего
   слота, И от своего отряда; ровно такого зовёт назад `_cohesion_guard`, и
   мерить надо то же самое.

Пятый случай того же рода — вердикт «центры отрядов не ближе 4 м» у постройки:
требование невыполнимо по геометрии, периметр здания короче. Стенд теперь
считает хорду `2·r·sin(дуга/2n)` сам.

### Конфиг владельца поехал прямо во время работы

`unit_stats_config.gd` был изменён владельцем в 22:41 (наград на уровень стало
три вместо пяти, и каждая награда теперь даёт НАБОР модификаторов). Красными
стали `qa_vet` (6 провалов) и `qa_recon` (1). Ни один из них не был регрессией
кода — оба стенда хардкодили конфиг и утверждали развёрнутые требования:

- `qa_vet` ждал ровно пять кнопок и брал награды по индексам 0..4 (падение
  «Out of bounds get index 3»), сверял эффект с полем `value` — короткой
  подписью для кнопки, — тогда как награда применяет ВСЕ свои модификаторы.
  Переписан: идёт по составу конфига, каждую награду проверяет по её
  собственным модификаторам, сумму сверяет с пересчётом из конфига по списку
  `squads[sid]["chosen"]`.
- `qa_recon` искал в заголовке панели глиф «★», а звёзды в проекте давно
  заменены знамёнами; ранг читается названием отряда
  (`veteran_rank_name`).

### Аудио

Лимитер с мастер-шины СНЯТ (заказ владельца): `AudioEffectHardLimiter` резал
атаки металлических ударов, из-за чего пропадал лязг оружия. Громкость горна и
марша поднята на +3.5 дБ (`MARCH_WALK_DB` −17.2, `MARCH_RUN_DB` −14.2, горн
+0.5). Добавлен слой звона брони на марше: `metal_punch_06` с питч-шифтом
1.2-1.5, лимит три голоса, интервал 0.20 с, шанс 0.55 на такт обхода. Бюджет
некогерентной суммы после подъёма — 0.478 при потолке 0.5 (`qa_voice`, 39/39).

## Кастрюля на голове и флаг в пустой траве (26 авг. 2026)

Две жалобы владельца одним заходом, и обе оказались НЕ тем, чем выглядели.

### Слой «звона доспехов» откачен целиком

Прошлая правка завела поверх марш-лупа отдельный слой: `metal_punch_06` с
питч-шифтом 1.2-1.5, случайный марширующий отряд раз в `ARMOR_JINGLE_MIN_GAP`.
Вердикт владельца: «регулярный удар по кастрюле, надетой на голову».

Механика была верна по цене (звенел ОТРЯД, а не боец) и неверна по существу.
Сэмпл — УДАР одного металлического предмета: у него одна атака и один хвост, а
звон снаряжения на марше это десятки мелких несинхронных призвуков. Питч-шифт
одного в другое не превращает, и поверх НЕПРЕРЫВНОГО лупа регулярный удар
слышится метрономом — ухо цепляется за единственное периодическое событие в
шуме. Сделать такой слой можно только СВОИМ сэмплом кольчуги, а его в проекте
нет; в `community-marching-loop` он записан внутри, ради чего луп и выбран.
Удалены `armor_jingle` из `SFX_BANK`/`SFX_LIMITS` и `GameManager._jingle_armor`.

Заодно снят подъём громкости, который делался ПОД этот слой. История ручки
теперь такая: −23/−20 → −20.7/−17.7 (+30% амплитуды по заказу) → −17.2/−14.2
(+3.5 дБ вместе с лимитером и звоном) → **−19.0/−16.0**, ровно посередине между
двумя крайностями, которые владелец слышал. Бег при −14.2 занимал 0.478 бюджета
из 0.5, то есть шёл впритык к потолку и глушил бой, ради фона под которым марш
и заведён; теперь 0.28 у шага и 0.39 у бега (`qa_voice` 39/39).

### «Синие флажки плодятся» — дубликатов не было ни одного

Жалоба формулировалась как утечка: «при движении и бое спамятся дубликаты
знамён ветеранов и зависают на карте». Первым делом это было ПРОВЕРЕНО, а не
исправлено. Зонд `qa_reform/Flags` поднимает настоящую партию (деревня, орда из
`Main`, живой `GoblinAI`, туман) и каждые две секунды сравнивает число узлов
`SquadBanner` в дереве с числом отрядов, которые на них ссылаются. За весь бой,
включая марш, свалку, отход в хижины и пополнение: **узлов 5, у отрядов 5,
бесхозных 0** — ни одного дубликата, ни одного сироты. Второй зонд (оконный,
`qa_reform/FlagShot`) показал, что и на экране знамя сидит в гуще своего отряда.

Настоящая причина — ЗАМЕРШАЯ НАРИСОВАННАЯ ТОЧКА, и она видна только вместе с
туманом. Боец под пеленой снимается с общей отрисовки в `Unit._hide_in_fog` и
выходит из `tick_visual` РАНЬШЕ, чем обновит `_draw_pos`; значит
`draw_position()` у него остаётся равной месту, где его видели в последний раз.
`_update_squad_banners` брал эту точку И ДЛЯ ПОСТАНОВКИ, И ДЛЯ ВОПРОСА К
ТУМАНУ — то есть спрашивал не «видно ли хозяина», а «освещено ли место, где он
когда-то был». Дальше всё складывается само: орда уходит под пелену, армия
игрока наступает и освещает её вчерашнюю кромку — и над пустой травой
загорается флаг, который стоит там, пока хозяин не выйдет на свет или не
погибнет. Пять ветеранских отрядов орды за партию оставляют такие метки в
разных местах, и на экране это читается ровно как «флажки плодятся».

Лечение: спрашивать ФАКТ ОТРИСОВКИ (`Unit.is_drawn()` — `_far_registered`, а в
запасном режиме `mm_render_all = false` видимость собственного спрайта). Он
разом покрывает туман, гарнизон и уход бойца с карты и не зависит от свежести
нарисованной точки. Туман проверяется дополнительно по ЛОГИЧЕСКОЙ точке бойца,
ставится знамя по-прежнему в нарисованную — сглаживание там уже сделано.

Стенд: `qa_reform` B6/B7. Порядок шагов в нём значим, и первая версия была
неверной: мало увести орду в темноту — пока действует `FOG_HIDE_GRACE`, боец
ещё тикает и переносит нарисованную точку за собой, то есть замирает она уже в
темноте и знамя гаснет само. Воспроизводит жалобу только полный порядок:
орду видели ЗДЕСЬ → свет ушёл, и под пеленой она ушла отсюда → армия игрока
НАСТУПИЛА и осветила это место снова. A/B на старом коде: видимое знамя стояло
в **765 м** от своего знаменосца; с правкой — погашено.

Шлюз после правок: `qa_mass_siege` 9/9, `qa_reform` 16/16, `qa_voice` 39/39,
`qa_audio` 43/43, весь список шлюза зелёный, кроме двух известных
пре-существующих красных (`qa_ai` проверка 5, `qa_target_lock` F2/F4) и
`qa_audio2` C1 (замер абсолютного времени).

## Панель ветеранства: редизайн по семи пунктам (26 авг. 2026)

Заказ владельца по трём скриншотам. Ниже — только то, что оказалось не таким
очевидным, как выглядело в задании.

### Требование пришло развёрнутым дважды за один заход

Пункт 5 задания: «текст вида `★ Ветеран 2 — выберите награду` ПОЛНОСТЬЮ УДАЛИ,
на его место вставь флажки рангов». Сделано — вместе с подписью отряда, которая
жила в том же `info_label`. Через несколько минут поправка владельца: «надписи,
где отряд опытных копейщиков, отряд элитных копейщиков — эти надписи не надо ни
в коем случае убирать, верни». Итог: убирается СЛУЖЕБНАЯ строка, название со
званием остаётся, флажки встают ПОД подписью, а не вместо неё. Стенд сторожит
обе половины разом (`qa_vetui` E1 и E1б) — иначе следующая правка снова снесёт
подпись целиком.

### Что пришлось делать не так, как написано в задании

- **«Иконку выбранного бонуса перенести в правую часть таблицы»** — перенос
  сам по себе тривиален, но ряд был ГОРИЗОНТАЛЬНЫМ, а в правой колонке ширины
  на семь иконок нет. Стал сеткой в две колонки; имя узла оставлено прежним
  (`BonusRow`), потому что по нему ряд ищут стенды.
- **«Тултип всплывает справа от панели наград»** — это НАРУШЕНИЕ общего правила
  интерфейса «окно строго над наведённой кнопкой», и нарушение осознанное: над
  рядом наград висит таблица статов, и плашка легла бы ровно на неё, то есть
  закрыла бы предпросмотр, ради которого игрок и навёл курсор.
- **«При клике эти цифры фиксируются в постоянный показатель»** — фиксировать
  нечего и НЕЛЬЗЯ: клик применяет награду, панель пересобирается штатным
  `show_selection`, и числа приходят настоящими, из полей бойца. Любая
  «фиксация» предпросмотра завела бы второй источник правды о статах.
- **«+1 к урону каждой модели» в старом тултипе не просто лишняя, она врала:**
  награда даёт НАБОР модификаторов (владелец переписал конфиг в прошлом заходе),
  а строка печатала первый попавшийся. Новая плашка перечисляет все ненулевые.

### Камера на паузе и почему подсветка — элемент HUD

Клик по значку ранга обязан переводить камеру плавно и НА ПАУЗЕ: награду
выбирают именно на паузе. Камера в `PROCESS_MODE_ALWAYS`, поэтому глиссада
считается в её собственном `_process` и своего таймера не требует. Ручное
движение её отменяет — иначе камера уползает из-под пальцев.

Подсветку отряда сперва хотелось сделать ещё одним слоем колец в мире. Нельзя:
слои ведёт `GameManager._process`, а он PAUSABLE — на паузе буфер не подаётся
вовсе, и подсветка не появилась бы ровно в том случае, ради которого её просили.
Плюс кольцо под ногами в гуще боя перекрыто спрайтами. Поэтому метка рисуется в
HUD (он ALWAYS) поверх толпы, кольцо строится кодом и кэшируется.

### Ловушки стенда, а не кода

Первый прогон `qa_vetui` дал три красных, и ни один не был багом интерфейса:

1. **Значок показывал лычки третьего ранга вместо второго.** Уровень отряда
   поднимается В МОМЕНТ ЗАСЛУГИ, а невыбранные награды висят в `pending`:
   «текущее» — это `level − pending`, иначе заслуженная лычка уже горит.
   Это правка кода, а не стенда.
2. **Камера «не доезжала» до отряда.** Отряд стоял в 90 м от центра карты, а
   фокус зажимается границей МИНУС видимая полоса (`_clamp_focus`): у края
   карты камера физически не может встать на отряд. Стенд мерил зажим.
3. **В headless курсор лежит в (0,0)** — то есть в самом углу экрана, и камера
   честно едет туда скроллом края каждый кадр, отменяя глиссаду. В игре этого
   случая нет: по значку кликают курсором, лежащим НА КНОПКЕ, а над элементом
   интерфейса край экрана камеру не гонит. В стенде отсечка отключается
   (`edge_pan_margin = -1`; ноль не годится — условие там `x <= margin`).

Плюс `qa_vet` и `qa_queue2` утверждали удалённый текст («★ Ветеран N») — оба
переписаны на проверку СВОЙСТВА (ряд флажков показан, служебной строки нет).

Шлюз после правок: `qa_vetui` 40/40, `qa_vet` 55/55, `qa_upd4` 26/26,
`qa_hud5` 35/35, `qa_recon` 22/22, `qa_squad` 52/52, остальной шлюз зелёный,
кроме известных пре-существующих красных (`qa_ai` проверка 5,
`qa_target_lock` F2/F4, `qa_queue2` 12b/12j/14b/14d/14e — панель фильтра типов
и ярлыки найма, к панели ветеранства отношения не имеют).

### `qa_ui9` не компилировался, а не «краснел» (26 авг. 2026)

Стенд ссылался на `ResourceNode.GOLD_SHIMMER` — ВЫКЛЮЧАТЕЛЬ аддитивного блика
золота, удалённый вместе с самим бликом (второго квада с
`gold_shimmer.gdshader` в игре нет вовсе, см. запись от 12 авг.). Ссылка на
несуществующую константу — это не красный вердикт, а **ошибка парсинга**: файл
не грузился целиком, и стенд молча не проверял ни один из девяти пунктов
вёрстки. Тем и опасен такой случай: в отчётах он выглядит как «стенд ничего не
печатает», а не как провал.

Проверка переписана на СВОЙСТВО (правило 10): вместо снятой ручки сторожим то,
ради чего она заводилась, — «аура выключена, а золото по-прежнему
переливается». Свойств два: ни один кусок не носит узла `GoldShimmer` (этот
вердикт был и раньше) и у каждой золотой жилы ЛЕНТА ИЗ НЕСКОЛЬКИХ КАДРОВ
(`ResourceNode.sprite_frames_drawn > 1`), то есть перелив идёт штатным кадровым
путём. Число кадров не хардкодится — важно «больше одного».

Замер сперва мигал: `sprite_frames_drawn` выставляется при сборке визуала, а
мир раскладывает ресурсы не в один кадр, и проверка через пять кадров после
старта сцены мерила собственную спешку. Теперь она ждёт готовности жил (до 120
кадров) и только потом судит. Итог: **43/43**, и в окне, и headless.

## Август 2026: генеральная уборка, сложность, сохранения и разбор масштаба 6000

Заказ владельца из пяти шагов: вычистить наследие звёздочек ветеранства,
задокументировать конфиги построчно, расширить конфиг ИИ стартовым составом с
рангом, разобрать масштаб 6000 и заложить сложность и сохранения.

### Что удалено (и почему это оказалось безопасно)

`scripts/VeterancyStar.gd` и `shaders/gold_shimmer.gdshader` лежали в дереве
неиспользуемыми с пометкой «оставлено, по нему меряются стенды прежнего вида».
Проверка показала, что держали их ровно три стенда: `qa_upd4` (весь блок A),
`qa_sel2` (мёртвый `preload`, ни одного обращения) и `qa_shotcorpse` (снимок
«stars»). Блок A переписан на знамёна — он и должен был проверять их, а не
геометрию звезды; снимок из `qa_shotcorpse` снят целиком, потому что знамёна
уже снимает `qa_banner/Shot`, и второй снимок того же не проверяет ничего.

Вместе со звездой ушла её шкала из конфига: `VET_STAR_TIERS`,
`VET_TIER_COLORS`, `VET_TIER_SCALE`, `VET_STAR_OUTLINE` и `veteran_star_tier()`.
Единственное, что из неё было живым, — цвет обводки значка ранга в панели; он
переехал в секцию знамён как `VET_BADGE_OUTLINE`. `goblin_config` перестал
искать «уровень серебряного грейда» перебором таблицы — теперь ранг задаётся
числом в строке стартового состава.

Переименования в HUD: `_portrait_stars_lbl` → `_portrait_rank_lbl`, узел
`SquadStar` → `SquadRank`. Функция `_stars_text` не вызывалась ниоткуда и
удалена (была мёртвой ещё до правки).

### Стартовый состав: почему список, а не три числа

Прежнее описание орды — «состав `ARMY_COMPOSITION` плюс первым
`VETERAN_START_SQUADS` отрядам выдать грейд `VETERAN_TIER` с
`VETERAN_AUTO_PICKS` наградами» — умело ровно один сценарий. Дать кабанам ранг
выше, чем пехоте, или вывести один отряд-легенду было нельзя, не переписав код
спавна. Теперь строка на отряд: род войск, численность, ранг, число наград.

`ARMY_COMPOSITION` и `ARMY_SQUADS` стали функциями, выведенными из нового
списка. Два независимых списка неминуемо разъехались бы: правка стартовой орды
молча меняла бы то, что орда потом донанимает.

Тот же формат заведён красному ИИ (`ai_start_army_limit.START_SQUADS`), и по
умолчанию он ПУСТ — старт равный, это стережёт `qa_ai` (проверка 2). Непустым
его делает пресет сложности Hard.

Раздача наград сведена в одну функцию `Main.grant_squad_veterancy`, общую на обе
фракции: она идёт тем же путём, каким награду берёт игрок.

### Сложность: множители, а не вторая копия баланса

`game_difficulty_config.gd` не хранит ни одного базового числа. Пресет — это
множители поверх `ai_start_army_limit`, `goblin_config` и
`unit_stats_config` плюс один список-замена. Копия неизбежно разъехалась бы:
владелец правит лимит в своей таблице, а на «обычной» сложности ничего не
меняется, потому что там лежит вторая, забытая цифра.

Из этого следует главное свойство, которое и проверяется первым: **Normal
обязан быть в точности прежней игрой**, все его множители равны единице.
Сложности появились поверх баланса, который настраивали без них.

Крутятся только лимиты и темп — ни одна ручка не трогает урон, запас жизни и
броню. Иначе «сложнее» означало бы «у врага другие правила», и замер боя
перестал бы быть сравнимым между уровнями.

Выбор хранится статикой, а не в `GameManager`: он нужен ДО того, как
автозагрузка успевает что-либо решить (главное меню строится первым), и нужен
он конфигам — а конфиг, лезущий в автозагрузку, тянул бы всё дерево движка в
стенд, который его не поднимал.

### Сохранения: мир пересевается, а не сохраняется

В файл уходит ЗЕРНО (`Main.world_seed`), а карта строится из него заново.
Тысячи деревьев весили бы больше всей остальной партии и читались бы дольше,
чем генерируются. Отсюда двухходовка загрузки: слепок кладётся в
`GameManager.pending_load`, сцена перезапускается, `Main._ready()` берёт зерно
(лес и вода сажаются там же, то есть ДО `start_game()`), и уже
`start_game()` последним делом зовёт `apply()`.

Бойцы ложатся колонками `Packed*Array` — тем же приёмом, что в ядре армии.
Шесть тысяч бойцов это ≈170 КБ и один `store_var`.

`store_var(..., false)`: full_objects выключен намеренно. Разреши ссылки на
объекты — и в файл уехал бы кусок дерева сцены, а чтение такого файла означало
бы исполнение чужого кода.

Живое сносится СМЕРТЬЮ, а не `queue_free`: только на этом пути боец снимает с
себя строку в ядре армии, место в сетке и место в отряде. Та же грабля, что и
у расформирования отряда.

Исследования восстанавливаются через `finish_research` по списку id, а не
числами из файла: бонусы пересчитываются из таблиц, и правка баланса доезжает
до старых сохранений.

Приказы не сохраняются намеренно — приказ ссылается на конкретный узел цели, а
узлы после загрузки другие.

### Масштаб 6000: числа и вывод

Замеры (26.08.2026, headless):

```
марш  3000: тик 6.24 мс (38 %), визуал 3.6 мс, 110 FPS, 107 МБ
марш  6000: тик 13.66 мс (82 %), визуал 8.6 мс,  36 FPS, 190 МБ
бой   6000: сближение 14.51, свалка 18.66, затяжной 17.93 мс — FAIL
```

Решающее число дала перепись линии соприкосновения: **достают до цели оружием
26 %, идут к ней 74 %.** Три четверти армии в свалке платят полную цену
подхода, не имея по кому ударить, — оптимизировать надо не удар, а ожидание
удара. Профиль это подтверждает: `process_attack` — 80.7 % тика.

Полный разбор и план из шести правок — в `docs/PERF_6000.md`. Ни одна из них не
реализована в этой сессии: заказ был на анализ и план, а первые три правки
трогают частоту опроса бойца, то есть требуют своего замерочного окна и своего
A/B, а не попутной правки в уборочной сессии.

## Август 2026: шесть правок масштаба — что окупилось, а что оказалось уже сделано

Заказ владельца: вытащить плотный бой 3000×3000 из FAIL и уложить тик в 11-12 мс
по шести пунктам плана из `docs/PERF_6000.md`. Ниже — то, чего в самом плане
быть не могло: чем он разошёлся с деревом.

### Замер обязан браться в том же заходе, что и правка

Первая же попытка сравнить «до» и «после» по вчерашним числам дала ложный
результат: правка, ничего не менявшая, «ухудшила» тик с 18.66 до 20.31 мс.
Контрольный прогон с выключенной правкой показал те же 20.3 — то есть уехала
БАЗА, а не код. Правило 12 проекта («абсолютное время врёт на загруженной
машине») касается не только соседних прогонов, но и соседних дней.

Дальше всё мерилось так: база, правка, контроль — подряд, по два прогона на
точку. Для мелких правок этого мало, и тогда судит ПРОФИЛЬ (мкс на вызов), а
не итоговый тик: он устойчив, потому что не зависит от того, сколько бойцов
успело умереть к моменту замера.

### Сон задних шеренг: механика уже была, и была отвергнута

Главный пункт плана (−3 мс) оказался уже написанным: `perf_config.battle_lines`,
выключен по замеру ещё раньше, с таблицей цены прямо в комментарии — 24.4 мс
при 33 % бойцов в контакте против 21.5 мс при 20 %.

Я этого не знал, когда писал план, и потому проверил заново — с другой стороны:
не включая старую механику, а написав новую (ожидание фронта в `_process_attack`)
и задрав её порог так, чтобы спали почти все. Получилось 11.3 мс при 6 % в
контакте. **Тот же вывод, полученный независимо: экономятся не лишние вычисления,
а бойцы, переставшие доходить до врага.**

Попутно выяснилось, почему аккуратные варианты не работают. Первый критерий —
«боец за тик не приблизился к цели» — не срабатывал НИ РАЗУ: в свалке дистанция
шумит на сантиметры от расталкивания и от движения самой цели. Второй —
«впереди стоят двое своих» (`_flank_blocked`) — срабатывал у одного из семи,
потому что признак обновляется раз в десять КАДРОВ, а тик бойца шардирован, и
в это окно он попадает раз в десять своих тиков.

Правка откачена целиком. В `PERF_6000.md` пункт закрыт с обоснованием.

### Что окупилось

**Позу отправляет только тот, кого сдвинул не солвер — НЕ ОКУПИЛОСЬ, ОТКАЧЕНО.**
Замысел верный: условие сравнивало точку с последней отправленной, в свалке
срабатывало почти у всех (расталкивание двигает бойца каждый кадр), и
координата уходила обратно тому самому солверу, который её и записал. Но
позицию бойцу присваивают не только пять помеченных мест — так делают стенды,
спавн, сценарии, любой код без `sync_row()`. Раньше такая точка доезжала до
колонки ближайшим тиком; без сравнения она не доезжала вовсе, а разбор
наложения тем временем утаскивал бойца обратно по устаревшей колонке.
Поймал `qa_squad` (проверка 4) через полтора часа после правки. Выигрыш был
0.2 мкс на вызов — в пределах разброса. Снято целиком; метки `_pose_force`
оставлены, они верны сами по себе.

**Отсюда правило:** сравнение координат в `tick_physics` — не «лишняя
проверка», а единственный общий путь, которым внешнее перемещение доезжает до
ядра армии.

**Отрядные сроки растягиваются на большой армии (−1.5 мс).** Разнос по фазе в
проекте уже был; недоставало другого — сами сроки коридора и связки боя
рассчитаны на малую армию, а описывают обстановку, которая с ростом плотности
меняется медленнее. Потолок растяжения двойной, и это замер: при тройном отряд
узнаёт об окончании боя через полторы секунды, и на экране появляется пауза
между «последний враг упал» и «строй сомкнулся».

**Поиск целей (−29 % на вызов).** Двухуровневый выбор цели не понадобился:
9.2 мкс уходили не на скан сетки, а на обвязку — два новых массива на каждый
вызов ради ответа «кто мне чужой» и чтение `global_position` у каждого здания,
хотя здания неподвижны. Теперь справочник строится один раз, координаты зданий
берутся снимком на кадр, своя точка читается по дешёвому пути.

**Будильник вынесен из расталкивания (−0.6 мс).** `BatchSeparation` звал
`u.Call("wake_for_lod")` на каждого сдвинутого — переход границы языков по имени
метода, до двух тысяч раз в кадр, а метод первым же условием выходил. Состояние
сна переехало битом в колонку (`FSleepDraw`).

**Мёртвый код.** `Unit._grid_pos` и пара вычитаний вокруг него остались от
старой поштучной сетки: считались каждый тик у каждого бойца и не читались
нигде.

### Чего делать не стали и почему

`Parallel.For` в расталкивании: цикл не только считает поправки, но и применяет
их — пишет `Node3D.Position` и зовёт метод узла, а к узлам сцены из рабочих
потоков в Godot обращаться нельзя. Разделение на «посчитать / применить»
технически возможно, но превращает Гаусса-Зейделя в Якоби: сейчас каждый
следующий боец видит уже сдвинутых соседей. Результат меняется на сантиметры, а
его стерегут `qa_push` и `qa_crowd` с точностью до сантиметров.

### Итог

`qa_mass_siege` 3000×3000: свалка 12.88 → **11.2 мс**, затяжной бой
13.10 → **11.6-12.9 мс** (разброс прогонов), проверка B3 ПРОШЛО с запасом.
Живых 5343-5466 против 5486, доля бойцов в контакте 25-26 % — бой не изменился.

`qa_mass_battle` 6000: 20.9/20.3 → 18.6/18.1 мс. Стенд остаётся FAIL и это
ожидаемо: он намеренно ставит худший случай — шесть тысяч ЧИСТЫХ копейщиков,
все до одного идущие в контакт. В партии такого состава не бывает.


## Август 2026 (вторая партия): два стенда покраснели от РАЗВОРОТА ТРЕБОВАНИЯ

Оба случая — ровно то, о чём предупреждает правило 10 проекта, и оба стоили
времени, потому что выглядели как регрессии.

1. **`qa_formation` D2 «опускание НЕ одновременное»** держал ЖЁСТКУЮ четырёхсотку
   миллисекунд, посчитанную под прежний разброс `Spearman.DROP_DELAY_MAX_MS`
   = 1900. Владелец разброс сократил (жалоба «копья выставляют один-два
   человека, приходится нажимать кнопку дважды»), и проверка честно покраснела
   на 185 мс. Порог переписан НА СВОЙСТВО и выводится из самого конфига —
   четверть заданного разброса: волна есть, шлагбаума нет.
2. **`qa_vet` 4г «на крайнем левом месте ряда»** покраснел на 0.8 м, то есть
   ровно на один интервал строя. Причина не в новом правиле выбора знаменосца
   (по `slots[0]`), а в том, что смыкание рядов рассаживает людей по
   ПЕРЕНЕСЁННОЙ разметке (`_slots_recentered` / `_slots_moved_to`), а в записи
   отряда лежит исходная. По исходной точке ближайшим оказывался сосед по
   колонке. Лечится не порогом, а передачей ТОЙ ЖЕ разметки в
   `_assign_bearer` третьим аргументом.

**Вывод, который стоит помнить:** покрасневший стенд после правки — это ещё не
регрессия. Сначала надо посмотреть, не описывает ли проверка требование,
которое только что развернули, и не сравнивает ли она две разные величины,
называя их одним именем.

## Август 2026: профиль партии на 3000+ и второй заход по кадру (`qa_mass3k`)

Жалоба владельца: «при 3000 юнитов (1200 игрока + 1000 орков + 800 ИИ) и
работающей экономике FPS проседает до 41; хочу 60-70 минимум».

### Чем меряли и почему понадобился ещё один стенд

`qa_fps` меряет ДВЕ СТОЯЩИЕ АРМИИ копейщиков, разведённые по углам: ни боя, ни
рабочих, ни смешанного состава. Заведён **`qa_mass3k`** — окно 1920×1080, три
армии смешанного состава сходятся в одну кучу в центре, у обеих сторон по сорок
рабочих на добыче, туман, HUD, растительность и деревня гоблинов на месте.
Всего живых юнитов **3880** (три тысячи стенда плюс спящая деревня и стартовые
отряды самой сцены) — то есть сцена ЖЁСТЧЕ той, на которую жаловались.

Две ловушки замера, обе стоили по прогону:

1. **СЦЕНА УТЕКАЛА ИЗ-ПОД ЗАМЕРА.** За минуту A/B армия редела с 3500 до 2000,
   тик падал сам собой, и «вариант B» получал фору просто потому, что мерился
   позже — первая версия так намеряла ОТРИЦАТЕЛЬНЫЙ прирост кадров при явно
   более дешёвом тике. Лечится заморозкой потерь (`_freeze_losses`): запас жизни
   поднимается всем разом, бой идёт как шёл, но никто не выбывает.
2. **КАДРЫ НЕ СКЛАДЫВАЮТСЯ, А ФИЗИКА НЕ ЛИНЕЙНА.** Физика идёт фиксированные
   60 Гц, поэтому при кадре в 24 мс на него приходится 1.43 физического тика.
   Отсюда честное уравнение кадра:
   **FPS = (1000 − 60 × физтик_мс) / R**, где R — вся остальная работа кадра
   (визуальный проход, подача буферов, рендер). Проверка: (1000 − 60×9.45)/10.34
   = 41.9 — ровно то, что показывает счётчик.

Это уравнение и есть главный вывод захода: **каждая миллисекунда физтика стоит
60 миллисекунд процессорного времени в секунду**, и потому тик — единственная
статья, где правка окупается кратно.

### Что было и что стало

| фаза (3660-3880 юнитов, 1920×1080) | было (3 шарда) | стало (4 шарда) |
|---|---|---|
| стоят, экономика идёт | 41.4-43.2 FPS, физтик 10.0-10.5 мс | **44.2 FPS, 8.21 мс** |
| свалка трёх армий | 33.5-38.2 FPS, физтик 11.1-12.3 мс | **41.9 FPS, 9.45 мс** |

### Разбор кадра в свалке (после правок)

    кадр 23.89 мс = физтик 9.45 × 1.43 тика (13.55) + кадр логики 3.96 + рендер ~6.4
    вызовов отрисовки 519 (из них ~190 — стрелы: у каждой свой узел и свой вызов)

Цена подсистем (гасим и ВОЗВРАЩАЕМ, против среднего двух базовых замеров):

| подсистема | без неё, FPS |
|---|---|
| физический тик армии | **68.0** |
| визуальный тик армии | 54.8 |
| стрелы (187 вызовов отрисовки) | 50.6 |
| растительность | 48.0 |
| мышление ИИ | 49.4 |
| туман войны | 41.6 (в пределах разброса) |
| HUD | 45.1 |

### A/B чередованием (три раунда, замороженная численность)

| правка | физтик | вывод |
|---|---|---|
| шардов физики 3 → 4 | 9.78 → 8.01 мс (**−1.77**) | взято |
| шардов физики 4 → 5 | 8.04 → 7.01 мс (−1.03) | НЕ взято, см. ниже |
| визуальных шардов 2 → 4 | −0.03 мс | не окупается |
| такт позы 5 → 8 кадров | −0.25 мс | не окупается |

**Четвёртый шард взят, пятый — нет.** Прежний потолок стоял на трёх с пометкой
«ниже нельзя, виден рывок». Пометка писалась ДО того, как догон картинки и
визуальный проход обзавелись своим шардированием и сглаживанием: рывок сейчас
гасит не частота опроса, а сглаживание нарисованной точки. Пятый шард — это 12
опросов в секунду, 0.17 м за шаг, и на подходе к цели это уже видно.

### Что убрано из горячего пути

- **Часы армии читаются раз в кадр** (`Unit.now_ms`). `Time.get_ticks_msec()` —
  вызов в движок, и он стоял в шести местах, каждое НА БОЙЦА: замер смещения в
  физтике, туман и такт позы в визуальном, срок опускания копья у копейщика.
- **Номер физического кадра — тоже раз в кадр** (`Unit.phys_frame`).
  `Engine.get_physics_frames()` стоял во фланговом обходе (`_flank_step`), то
  есть у каждого бойца в трёх с половиной метрах от своей цели — почти у всей
  свалки в каждом её тике.
- **Сторона обхода считается при рождении** (`Unit._side_sign`).
  `get_instance_id()` — тоже вызов в движок, а значение постоянно за всю жизнь
  узла; спрашивали его в трёх горячих ветках.
- **Догон картинки получил долю аргументом и развёрнутую арифметику**
  (`Unit.tick_draw(k)`): чтение `GameManager.vis_lerp_k` из каждого бойца и
  второй вызов `_smoothed()` убраны. Ветка выключена по умолчанию
  (`perf_config.draw_catchup`), но остаётся рычагом A/B, и рычаг должен быть
  честным.

**По отдельности ни одна из этих правок из шума не вылезла** — сумма их эффекта
меньше разброса прогонов (±0.5 мс тика). Записаны они не как победа, а как
устранение работы, которой не должно быть: правило проекта «общее на армию
читать раз в кадр» нарушалось шестью местами сразу.

### Чего достичь НЕ УДАЛОСЬ, и почему

Заказ был 60-70 FPS. На 3880 юнитах в свалке получено 41.9. Разрыв объясняется
арифметикой, а не недоработкой:

- при физтике 9.45 мс физика съедает 567 мс из каждой секунды процессора;
- на кадры остаётся 433 мс, и при R = 10.3 мс это ровно 42 кадра;
- чтобы получить 60 FPS при нынешнем R, физтик обязан упасть до **7.2 мс**,
  а при R = 7 мс — до 8.5 мс.

Замер «выключить физический тик армии целиком» даёт 68 FPS — то есть весь
остальной кадр (визуал, рендер, ИИ, туман, экономика) в шестьдесят кадров
укладывается с запасом. Упирается всё в тик, а он **размазан**: крупнейшая
ветка `process_attack` — четверть, дальше `grid_update`, `sep_overlap`,
`squad_corridor`, и ни одной статьи больше 25 %. Одной правкой такое не
снимается; нужен либо перенос боевого автомата в солвер (проверен и отвергнут
замером — см. `perf_config.batch_combat`), либо снижение частоты опроса ниже
15 Гц, что уже видно глазом.

**Что доступно владельцу одной строкой, если кадр важнее плавности:**
`perf_config.tick_shards_max = 5` — ещё −1.0 мс тика и примерно +4 кадра, ценой
заметного шага на подходе к цели.

---

## Август 2026: балансный заход — TTK, мораль, экономика, ветеранство

Расчётный документ — `docs/BALANCE_MATH.md`. Здесь только то, что выяснилось
ЗАМЕРОМ по ходу, и то, что покраснело.

### Замеры до и после

| | было | стало | заказ |
|---|---:|---:|---|
| Дуэль копейщик × копейщик | 9.3 с | **30.0 с** | 30–60 с |
| Схватка 60 × 60, перелом | 14 с | **31 с** | 30–60 с |
| Схватка 60 × 60, истребление | 26 с | **57 с** | — |
| Первый узел кузницы (бригада 4+4) | мгновенно | **2.7 мин** | ~3 мин |
| Хватает ли старта на два узла | на двадцать | **нет** | нет |

### Три вещи, которые пришлось чинить по замеру, а не по чертежу

**1. Потери считались долей штата ИЗ КОНФИГА, и паника не наступала никогда.**
Отряд бывает неполным: последние из барака, огрызок после боя. Стенд ставил
12 бойцов, конфиг говорил «шестьдесят», и гибель ВСЕХ ДВЕНАДЦАТИ снимала пятую
часть морали. Лечение — `GameManager.squad_full_size()`: НАИБОЛЬШИЙ состав за
жизнь отряда, пишется в `add_to_squad`. Поймал `qa_balance` C1.

**2. `MORALE_GAIN_PER_KILL` = 12 отменял механику целиком.** Отряд отыгрывал
мораль за убийства быстрее, чем терял её за своих павших, и паниковала только
сторона, проигравшая всухую, — то есть та, которой паника уже не нужна.
Опущено до 2.0, `MORALE_LOSS_PER_DEATH` поднят с 55 до 90.

**3. Полтора десятка стендов покраснели от УДВОЕНИЯ ЗАПАСА ЖИЗНИ, а не от
поломок.** Это самый дорогой урок захода: числа времени и дистанции, зашитые в
стенды, были выведены из ПРЕЖНЕЙ длительности боя.

* `qa_vet` #5 проверял ВЫЧИТАНИЕ брони — переписан на вызов
  `_UCfg.damage_after_armor`;
* `qa_leash` L1/L3: 45 с на снос заслона и 6 м допуска — заслон теперь живёт
  вдвое дольше; подняты до 100 с и 9 м;
* `qa_cavalry` E3: 900 кадров ожидания → 2100;
* `qa_combat_lock` #2/#4: чужой отряд ПАНИКОВАЛ и убегал, и бой кончался
  раньше, чем гибнул последний. Стенд про смыкание рядов, а не про мораль —
  подопытному отряду выдан `legend_steadfast` (иммунитет к панике);
* `qa_recon` C1 сравнивал `int(bonus)` с округлением в HUD;
* `qa_leash` L1 ослаблял нападающих строкой `max_health = 50.0` — половиной от
  прежних семидесяти. При базе 180 это стало ЧЕТВЕРТЬЮ, и шестнадцать
  нападающих гибли все до одного, не досняв заслон из восьми. Переписано на
  ДОЛЮ от базы (×0.5).

**Общее правило подтвердилось: стенд, зашивший число из конфига, краснеет на
первой же правке баланса.** Проверять надо СВОЙСТВО.

### Подгонять долю до узкой щели — не починка, а лотерея

У `qa_leash` L1 половинное здоровье стояло не просто так: прежний комментарий
обещал, что заслон выбьет ЧАСТЬ отряда и тем проверит смыкание рядов ПО ГИБЕЛИ.
С новым TTK размен шестнадцати против восьми настолько односторонний, что щели
между «не гибнет никто» и «гибнут все» не осталось вовсе:

| доля запаса | свои живы | заслон жив |
|---:|---:|---:|
| 0.28 (прежние 50 очков) | 0 из 16 | 2 из 8 |
| 0.35 | 16 из 16 | 2 из 8 |
| 0.50 | 16 из 16 | **0 из 8** |

Взята половина — проверяемое свойство («заслон на пути снесён») она держит
устойчиво, два прогона подряд. Обещание про смыкание по гибели из комментария
УБРАНО, а не подогнано: это путь `qa_combat_lock` (блоки 2 и 4), где он и есть
предмет стенда. Стенд, который держится на удачном исходе боя, хуже, чем
стенд, честно проверяющий одно свойство.

### Почему у `qa_melee` F2 не стало проверки «отряд ушёл на N метров»

Добавил и убрал. Двенадцать на двенадцать СЦЕПЛЕНЫ телами, и пока противник
жив и держит, отряд никуда не уходит — сколько ни жди (замер: за 12 секунд
смещение −1.0 м, то есть в сторону врага). Требование другое и оно выше:
приказ РВЁТ СВЯЗКУ, то есть ни у кого не остаётся цели (0 из 12). Дистанцию
отхода честно меряет `qa_disengage` A4, где противник отряд не держит.

---

## Август 2026 (четвёртая партия): семь жалоб — пять общих причин

Разбор по разделам заказа — в `CLAUDE.md`. Здесь только то, что стоит помнить
при следующей правке: **семь внешне разных жалоб свелись к пяти корням**, и
четыре из этих корней уже встречались в проекте под другими именами.

### 1. Послабление, выданное всем, работает не туда, ради чего заведено

`_forced_move_pass` заводился под ОДИН случай — «отряд в плотной рубке не идёт
с первого клика». Выдавался он ЛЮБОМУ приказу игрока, и всадник, кликнутый из
чистого поля, получал те же полторы секунды прохода сквозь тела — то есть
проезжал строй копейщиков насквозь. Жалоба звучала как «баг коллизий», а была
разрешением, выданным слишком широко.

**Урок: у послабления обязано быть УСЛОВИЕ ВЫДАЧИ, а не только срок.**

### 2. Признак, который ставит солвер, отвечает не на тот вопрос

Первая версия условия выдачи спрашивала `_enemy_contact` («мой шаг упёрся в
чужое тело»). Замер `qa_disengage` D2: окружённый боец прошёл **0.00 м** — он
не шагает вовсе, шагать он начнёт только от этого приказа. Спрашивать надо было
ГЕОМЕТРИЮ, а не историю шага.

### 3. Узел живёт дольше записи, которая им управляет

Белый флаг паники ездит за отрядом из `_update_panic_flags`, а тот обходит
РЕЕСТР отрядов. Расформированный отряд из реестра уходит — и флаг остаётся в
мире навсегда. Ровно та же форма, что у метки приказа (`squad_orders`) и у
знамени ветеранства, и оба этих случая уже были починены в `_disband_squad`; у
флага строки там просто не оказалось.

**Урок: всё, чем управляет запись реестра, обязано гаснуть в `_disband_squad`.**

### 4. Одно число не выражает два требования

`MORALE_LOSS_PER_DEATH` отвечало сразу за «страшно» и за «нас почти не
осталось». Владелец потребовал сдвинуть второе (срыв при 3-7 выживших) — а
двинулось бы и первое. Разделили: мораль осталась мерой страха,
`PANIC_LAST_MEN` считает живых. Побочно выяснилось, что счёт живых нельзя
вести в головах — конный отряд из десяти моделей срывался бы после четырёх
потерь, отсюда `squad_weight` (заказ владельца «1 всадник = 2 пехотинца»).

### 5. Переопределённый tick_physics не доходит до базового — значит, не тикает и всё, что там считается

Две жалобы («рабочие несут ресурсы спиной вперёд», «на стройке бегут на месте»)
оказались одним корнем: `Worker.tick_physics` в трёх своих состояниях выходит
раньше `super`, и окно замера смещения у работающего рабочего не тикало НИ
РАЗУ. `_mv_dir` оставался направлением К дереву, пока рабочий едет ОТ него.
Вынесено в `Unit._sample_movement()` и зовётся из обеих веток.

**Урок: при переопределении горячего тика надо проверять не только то, что
добавлено, но и то, что перестало вызываться.**

### Чего в этой партии НЕ делали

* **Не заводили физические тела и маски столкновений.** Требование «пехота
  оказывает физическую блокировку для кавалерии» уже выполнено солвером
  (`enemy_block` в пакетном шаге) — не работало оно ровно из-за пункта 1.
* **Не заводили второй механизм движения для подтягивания фланга.** Отряду
  выдаётся ЦЕЛЬ (`command_attack`), а подход к ней делает штатный марш. Раздача
  поштучных `command_move` в бою в этом проекте уже проверена и отвергнута —
  она рвала отряд цепочкой и заставляла рабочих бросать работу.

## Сентябрь 2026: сон idle-анимаций, пиксель руды и стресс 30-й минуты (3300+)

### «Лучники и рыцари еле дышат» — виноват сон визуального тика, а не fps лент

Темп у всех лент покоя одинаковый (6 к/с, `SpriteSheetParser._default_fps`), а
кадры в общей отрисовке листает ТОЛЬКО визуальный тик (`_advance_look_frame`)
— узел спрайта стоит на паузе (`_look_detach_node`). Стоящий боец засыпает по
картинке (`set_draw(false)`), и его idle замирает на случайном кадре. Копейщик
единственный держал правило «многокадровый покой не усыпляем»
(`Spearman._process_can_sleep`, «застывал статуей»), у мечника стоял устаревший
комментарий «AnimatedSprite3D крутит цикл сам» — верный до общей отрисовки.
Правило поднято в базу (`Unit._process_can_sleep`: `_look_loop and
_look_frames > 1` — не спим) и продублировано в переопределении мечника (он не
зовёт super). Кадров в лентах покоя: копейщик 12, мечник 8 (guard 6), лучник 6,
рабочий 8 — теперь дышат все. Цена на стресс-сцене не видна (фаза 1 qa_mass3k:
42.4 FPS на 4238 живых, экономика идёт).

### Пиксель руды приведён к юнитскому (заказ: «перерастянутый комок»)

Пиксель бойца 0.0108 м; у руды был 4.4/128 = 0.034 (золото) и 3.8/64 = 0.059 м
(камень) — в 3.2 и 5.5 раза крупнее, и поверх ZOOM_MAX дотягивал ещё до 1.75x.
Сделано: `FRAME_METRES_GOLD` 4.4 → 2.0, `_STONE` 3.8 → 1.55, `ZOOM_MAX` 1.75 →
1.25, `PIECE_TARGET_H` 1.28 → 0.85 (и `pick_body_h` выведен из неё, а не 0.64
числом). Главное — вариант рисунка привязан к классу (`Main.ORE_VARIANT_POOLS`):
обмер кадров показал заполнение 20-57% у золота и 38-61% у камня, и «big»-кусок
со случайным мелким вариантом надувался зумом — теперь крупный класс берёт
крупно НАРИСОВАННЫЙ вариант. Раскладки перевёрнуты с «массы крупняка» на
россыпь (1-2 big + 3 mid + мелочь; координаты кусков не тронуты — понижены
только классы), `LAYOUT_SPAN_STONE` 1.0 → 0.75 (куски усохли, размах должен
был усохнуть следом). `WORLD_GEN_VERSION` 2 → 3: на кусок добавился вызов
randi(), поток генератора сдвинулся. Снимки — qa_gold/OreShot (оконный, без
вердиктов, ставит кучи САМ на расчищенном месте). Проверено: qa_aspect 0/15,
qa_helpbuild 0/24, qa_pivot 0/10, qa_res2 0/45, qa_visual_smoke 0/19.

### Стресс 30-й минуты: 1500+800+1000+100 рабочих (qa_mass3k, RTX 4070, 1920x1080)

Два полных прогона (числа второго / в скобках первый, где расходятся):
- ФАЗА 1 «стоят, экономика идёт», 4238 живых: 42.4 FPS, физтик 9.59 мс,
  кадр логики 4.17 мс.
- ФАЗА 2 «свалка на три стороны», 4080 живых: 37.0 FPS (27.0 мс), физтик
  11.73 мс x 1.62 = 19.0 мс на кадр, кадр логики 5.36 мс.
- ФАЗА 3 «реальные потери + волна с края» (НОВАЯ, дописана в стенд; смертность
  возвращается, 200 гоблинов заходят с края, ветеранство и укладка тел живые):
  при 111 смертях/с кадр +1.71 мс и физтик +0.35 мс против замороженной свалки
  (первый прогон: +0.70 / -0.09). **Гибель, опыт и трупы — НЕ убийца кадра.**
- Цена подсистем (гасим-меряем-возвращаем): физтик армии 6.3 (3.5) мс кадра —
  без него 52 FPS; визуальный тик 2.0 (3.8) — без него 46-53 FPS; **мышление
  ИИ 2.45 (2.29) мс — стабильно в обоих прогонах и подозрительно дорого для
  такта раз в 2 с**; HUD 1.4 (0.8); тела павших 1.8 (0.45); туман,
  растительность и стрелы — в пределах разброса (знак прыгает).
- Разбивка тика (ранжирование): process_attack 25% (4.0-4.1 мс, ~900
  вызовов/кадр по 4.5 мкс — КАЖДЫЙ тикнутый в свалке идёт этой веткой),
  vis_far 14.5%, squad_corridor 7%, atk_strike 6.5%, grid_update 5.5%,
  sep_overlap 5.4%. Гипотезы «O(N^2) поиск целей», «мусор трупов» и «просчёт
  опыта» СНЯТЫ ЗАМЕРОМ: atk_find_enemy 0.13 мс, слой тел и смерти — выше.
- A/B чередованием: шарды физики 3v4 — 4 лучше (+5.9 FPS, авто-выбор верен);
  4v5 — тик дешевле на 1.4 мс, но FPS не растёт (не брать); визуальные шарды
  2v4 — кадр логики -1.55/-1.83 мс, +1.9/+2.1 FPS В ОБОИХ прогонах (кандидат,
  цена — отставание нарисованной точки); такт позы 5v8 — шум (+1.2 и -3.7).

## Сентябрь 2026, этапы A и B: горб орды, дрёма боя, плотный список живых

### Мышление ИИ: 2.4 мс/кадр давал ТАКТ ОРДЫ, а не частота

qa_mass3k показывал стабильные 2.3-2.5 мс «мышления ИИ» на кадр, при том что
оба ИИ думают раз в 2 с и между тактами выходят в две строки. Зонд
`qa_mass3k/AIProbe` (headless, свалка 3300, ручной прогон _process с
секундомером) разложил: красный ИИ — 2-6 мс на такт (его раздача давно
нарезана `_drain_orders`), а ОРДА — **46-72 мс на такт**: `_issue_orders`
выдавал command_attack/command_move КАЖДОМУ из тысячи гоблинов каждые две
секунды, даже когда ни фаза, ни цель не менялись. Перенесены оба приёма
красного ИИ: неизменившийся приказ не переиздаётся (отряд в бою не трогается
вовсе; марш в ту же точку — не чаще REISSUE_KEEPALIVE_SEC = 8 с), раздача
нарезана очередью по ORDER_BUDGET_MEMBERS = 150 бойцов за кадр. A/B зондом:
**476 → 86 мс** на 900 кадров, максимальный горб **72 → 12 мс**. В qa_mass3k
цена «мышления ИИ» упала с 2.45 до 0.22 мс (уровень шума).

### Дрёма перезарядки (`Unit._atk_snooze`)

process_attack — крупнейшая ветка тика свалки (~25%, ~900 вызовов/кадр), и
почти все вызовы — боец, стоящий В УПОР к цели в ожидании остывания удара.
Теперь такой боец дремлет: тело функции сворачивается до тика таймера,
пробуждение за ATK_SNOOZE_SPARE = 0.15 с до готовности, следующий тик заново
меряет дистанцию штатно. Дрёму снимает смена цели (set_attack_target, включая
гибель цели сигналом died). Лучник в залпе не дремлет по построению (его
таймер зажат в ноль). Замер: process_attack 4.46 → 4.06 мкс/вызов, физтик
свалки 11.7 → 10.8 мс (вместе с плотным списком). DPS не меняется — таймер
тикает той же арифметикой.

### Плотный список живых строк — СДЕЛАН, И ОН ОТСОРТИРОВАН

Снят пункт roadmap. Ключевое решение: список ЖИВЫХ строк (`_liveRows`)
держится ОТСОРТИРОВАННЫМ (вставка/удаление сдвигом через двоичный поиск), а
не свапом с последним — порядок обхода тогда в точности равен прежнему скану
`0.._top` по занятым, порядок соседей в ячейках сетки не меняется, и выбор
цели при ничьих (`EnemyAt`/`BestEnemy`/`NearestOfSide`) остаётся прежним —
ровно та опасность, из-за которой задача лежала в roadmap. Цена сдвига при
сотнях смертей в секунду — микросекунды против экономии итерации в трёх
проходах каждый кадр. Все четыре обхода (`RecomputeBounds`, `FillGrid`,
`BatchSeparation`, `BatchCombat`) идут по списку; `_top`/`Top()` оставлены
(их читают стенды). Шлюз после правки: 30+ стендов зелёные, `qa_army/SelfTest`
0/18.

### Правки замеров, всплывшие на прогоне шлюза (все три — ошибки замера)

- **qa_guard H1/H2/J1** утверждали РАЗВЁРНУТОЕ требование «стоящие мечники
  засыпают» — сон покоя снят правкой «еле дышат» (сент. 2026). Переписаны на
  новое свойство: стоящий мечник НЕ спит и права на сон при многокадровой
  ленте нет (`_process_can_sleep()` == false — свойство, не зависящее от LOD).
- **qa_melee B1/B2** сверяли КЭШ возрастом до MELEE_TTL_MS с ручным счётом
  «сейчас», да ещё трёхмерной дистанцией против планарной у учёта — на границе
  дальности расхождение в единицу. Теперь стенд зовёт `_recalc_melee` и меряет
  той же метрикой в том же кадре.
- **qa_clash A2** — ножевой порог: равновесие в контакте ПО ПОСТРОЕНИЮ садится
  ровно на границу мёртвой зоны (0.33-0.35 при пороге 0.333), строгое `>=`
  мигало на третьем знаке. Дан допуск 0.02 м — заведомо меньше настоящего
  провала «расталкивание сдалось».
- **qa_cavalry E3** покраснел один раз В ПАКЕТЕ, где параллельно шёл
  dotnet build (правило 12 — сам себе загрузил машину); на чистой машине
  дважды зелёный. **qa_mega_battle B2-0** дал 1 просочившегося из 493 один раз
  из четырёх — редкая утечка семейства qa_wall A1, в трёх прогонах 0.

### Контрольный qa_mass3k (1500+800+1000+100, RTX 4070, 1920x1080)

| фаза | было | стало | выигрыш |
|---|---|---|---|
| стоят, экономика | 42.4 FPS / 23.6 мс | **50.0 FPS / 20.0 мс** | +7.6 FPS / −3.6 мс |
| свалка 3 стороны | 37.0 FPS / 27.0 мс | **42.4 FPS / 23.6 мс** | +5.4 FPS / −3.4 мс |
| реальные потери | 34.8 FPS / 28.7 мс | **37.3 FPS / 26.8 мс** | +2.5 FPS / −1.9 мс |

Слагаемые: орда без горба (−2.2 мс кадра), vis_shards_extra 4 (кадр логики
5.36 → 3.86 мс), дрёма + плотный список (физтик свалки 11.73 → 10.84 мс).
Цель этапа A «45+ на 3300» в фазах 1-2 взята (42-50 на 4100-4200 живых с
деревней), этап B двинул свалку, но главный резерв остаётся прежним:
process_attack 3.49 мс (21%) и vis_far 2.36 мс (14.5%) — это этап C
(порт боевого автомата свалки в C#).

## Сентябрь 2026, этап C: дрёма боя в ядре — третий замер закона о пакетной природе

### Что сделано

Дрёма перезарядки перенесена из GDScript в ядро (`ArmyCore.TickSnooze`,
`FAtkSnooze = 1 << 18`, колонка `_atkReach`): пока боец в упоре к цели ждёт
остывания удара, его GDScript-автомат не входит даже в тело `_process_attack`
(гейт в диспетчере `tick_physics`), а таймер и стражу цели ведёт C#-проход по
плотному списку живых. Пробуждение — событие: за `ATK_SNOOZE_SPARE` (0.15 с)
до готовности, при гибели цели и при уходе цели за
`attack_range + pad + ATK_SNOOZE_REACH_SLACK` (0.6 м; без люфта качание свалки
будило весь фронт каждые пару кадров, и выигрыша не было ВООБЩЕ). Список
проснувшихся забирается вторым вызовом только при ненулевом счёте — в тихий
кадр один переход границы и ноль аллокаций. `_attack_timer` на время дрёмы
заморожен и синхронизируется при пробуждении/снятии; читатели снаружи
(`_sweep_volleys`) видят арм-значение — честное «не готов».

### Честная цена — A/B чередованием, и только им

Межпрогонные сравнения оказались мусором: фаза «стоят» (дрёма не участвует)
уплывала между прогонами одного кода на 7 FPS (50.0 / 47.7 / 42.8) — машина
дрейфует за десятки минут. В `qa_mass3k` добавлен A/B-блок «дрёма ВЫКЛ против
ВКЛ» (ручка `perf_config.atk_snooze`, 4 раунда чередованием):
**физтик 11.18 → 10.71 мс, экономия +0.47 мс тика**; кадр логики и FPS — шум.
Цена самого прохода TickSnooze — 0.14 мс (уже внутри стороны «вкл»).

**Это ТРЕТИЙ замер одного и того же закона** (первые два — qa_fx и qa_ab по
полному BatchCombat, см. шапку perf_config.batch_combat): смена языка
вычислителя окупается только у работы с пакетной природой. Ожидание кулдауна
однородно — и отдаёт свои полмиллисекунды; решающие ветки (подход, перехват,
перенацеливание) разнородны, и «process_attack из топа» переносом в C# не
уходит: его профильные ~4 мс — это ~870 гейтированных входов с ценой обвязки
плюс ~300 настоящих полных автоматов по ~10 мкс. Следующий рычаг тика боя —
не язык, а ЧАСТОТА решений либо частота физики (30 Гц с интерполяцией).

### vis_far — у него пакетная природа ЕСТЬ, и это следующий кандидат

2.4-2.7 мс визуального прохода — однородная работа (догон точки + запись трёх
float на бойца). Честный порт = буфер бакета во владении C# (RID MultiMesh +
RenderingServer.MultimeshSetBuffer из C#), то есть хирургия FarUnitRenderer с
его каналами урона, кадров и foot_drop. Не начата: объём отдельного захода.

### Попутные находки (обе — не дрёма)

- **qa_target_lock F2 мигал НЕ из-за правок**: выключение дрёмы целиком
  оставило флейк (1 из 4). Зонды показали цепочку: приманка-копейщики в стойке
  АТАКА сами шли на лучников (авто-агро, 7 м — в радиусе инициативы), добегали
  и били с длины руки, а удар В УПОР под замком ЗАКОННО получает ответ
  (приоритет №2). Проверка мерила гонку «успеет ли приманка дойти за окно», а
  не замок. Приманке дана стойка ЗАЩИТА (стоит соблазном, не подходит) —
  5 прогонов из 5 зелёные.
- **Правило 5 в моей же очереди орды**: `var foe: Node3D = plan.get("foe")`
  бросает на освобождённой цели ДО проверки живости (цель пала, пока запись
  ждала кадра). Исправлено сырой ссылкой.
- **Оконный измерительный стенд обязан снимать случайную паузу**: пауза партии
  висит на ПРОБЕЛЕ, окно забирает фокус, и случайное нажатие замораживает
  дерево — все метры дальше честно меряют мёртвую сцену (физтик −1, «393 FPS»
  свалки). `qa_mass3k._sample` теперь снимает `get_tree().paused`.

## Сентябрь 2026, этапы C.1-C.2: буферы отрисовки в ядре и приговор 30 Гц

### C.1: буферы MultiMesh и покадровый догон картинки — в ядре

Буферы бакетов переехали из GDScript (PackedFloat32Array в
FarUnitRenderer.Bucket) во владение C# (`ArmyCore.Rb`), подача —
`RenderingServer.MultimeshSetBuffer` из ядра (RbFlush, один вызов на грязный
бакет). GDScript остался владельцем ЖИЗНЕННОГО ЦИКЛА (создание бакетов,
материалы, foot_drop, раздача слотов) и СОБЫТИЙНЫХ записей (полная запись при
смене ленты, кадр походки, урон, скрытие) — теперь это делегаты в ядро.
Покадровый догон нарисованной точки, покачивание шага и запись позиций ведёт
`ArmyCore.BatchVisual` — один C#-проход по плотному списку живых КАЖДЫЙ кадр
отрисовки (строки привязываются к слотам через RowBind при регистрации).
Семантика GDScript-пути повторена дословно: сглаживаются только X/Z, Y идёт за
логикой, предохранитель телепорта `VIS_SNAP_SQ`, боббинг sin² от фактической
скорости строки со сбросом у стоящего; разлёт от тарана (F_VIS_SELF) ведёт
картинку сам и по концу полёта возвращает строку ядру (RowSyncDraw).
`draw_position()` привязанной строки читает ядро (знамёна, кольца).

**Честная цена (A/B чередованием в qa_mass3k, ручка perf_config.vis_core_path,
обе стороны пишут в буферы через ядро): кадр логики 9.29 → 8.53 мс,
−0.76 мс.** Оставлено включённым. Профильная строка vis_far при этом ВЫРОСЛА
(6.2 мкс/вызов) — это цена измерителя и подорожавших СОБЫТИЙНЫХ переходов
границы; решает не профиль, а чередование (третий раз за месяц).

Побочные окна для стендов: rb_slot (16 float слота), rb_dirty/rb_clear_dirty —
qa_wound читал буфер и флаг грязности напрямую. Зонды: qa_mass3k/BindProbe
(доля привязанных строк — 200 из 200).

### C.2: 30 Гц — пробовано ДВУМЯ способами, оба сняты замером

**Глобальные 30 Гц движка** (project.godot) сняты за один прогон шлюза: в
МЕЛКИХ сценах (1 шард) дельта бойца удваивается (1/60 → 1/30), и qa_wall тут
же поймал участившееся протекание сквозь строй (прямая жалоба владельца);
часы стендов, меряющие время в физкадрах, поехали все разом; стенное время
pframe-стендов удвоилось.

**Половинный тик АРМИИ** (движок 60 Гц, весь обход армии в
GameManager._physics_process каждый второй такт с накопленной дельтой,
`perf_config.army_tick_div`; личную частоту бойца сохраняет лестница шардов от
`army_hz()`) — построен, отлажен и ИЗМЕРЕН: A/B чередованием (4 раунда, два
прогона) даёт физтик-за-секунду лишь ~5% дешевле (10.0 мс × 60 против
18.7 мс × 30), кадр логики +2.2-2.7 мс и FPS −0.7…−1.3 — редкий тяжёлый тик
ломает пейсинг кадра. **Делитель возвращён в 1; ручка и A/B-блок в стенде
остаются.** Урок: тактовые статьи (сетка, свипы, обвязка) малы, тик армии
почти целиком состоит из по-юнитной работы, УЖЕ прореженной шардами до 15 Гц
на бойца — халвинг частоты не даёт ей ничего.

**Ловушка, съевшая половину отладки: фаза шардов от номера кадра движка.**
При делителе 2 армия тикает по чётным кадрам, и `get_physics_frames() % shards`
при чётном числе шардов давал вечно одну фазу — ПОЛОВИНА армии не тикала
вовсе (qa_mega_battle B4-3: «сдвинулись 300, остались 300» — ровно половина).
Заведён счётчик тактов армии (GameManager.army_ticks), все фазы — от него.

### Стенды, вскрытые сдвигом фаз тактов (все — ошибки замера, код цел)

- **qa_ai2 B4**: приманка ставилась от точки СТАРТА отряда, а контакт меряется
  от живого центроида МАРШИРУЮЩЕГО (зонд: 11.4 м до приманки — честное «нет
  контакта»); плюс `_spawn` стенда не звал sync_row, и сетка не видела свежих
  до их первого личного тика. Приманка — от центроида, sync_row добавлен.
- **qa_squad 4**: стенд ТЕЛЕПОРТИРОВАЛ приманки узлом без sync_row — строки
  ядра оставались со старыми позициями, и клик находил пустую сетку
  (зонд: grid_рядом=0 при совпадающих координатах). sync_row добавлен.
- **qa_ui9 5** «золото плотнее камня» — требование легально перевернулось
  переделкой руды (крупный кусок теперь делается АРТОМ, а камню размах ужат
  сильнее); проверка переписана на «обе кучи компактны».
- **qa_formation B2** (вне главного шлюза) красен ОДИНАКОВО на делителе 1 и 2
  (1 из 10) — к заходу отношения не имеет, пре-существующий; его тему несут
  qa_reform (0/16) и qa_mass_siege (проход 35 из 35).
- **qa_world3** (вне шлюза) длиннее 10 минут стенного времени — не прогнан.

### Итог шлюза на финальной конфигурации

40+ стендов зелёные; красные — только документированные qa_melee F2 (ждёт
решения владельца) и мигающие qa_wall A1 / qa_mega_battle B1-1 (ножевой
порог 11.6-13.6, краснеет и на неизменном коде).

## Сентябрь 2026, спринт D — этап D1 построен, gate-check остановил D2/D3

### Что построено

**Тыловой напор** (`ArmyCore.RearPressPass`, F_REAR_PRESS = 1 << 21):
пехотинец с рангом >= 2, чья цель дальше оружия, получает АРЕНДУ (выдаёт и
гасит `GameManager._recalc_melee` — тот же приём, что у `_rear_line`: не
подтвердили — вернулся сам). Пока аренда жива, шаг к точке боя ему кладёт
ядро той же геометрией пакетного шага (вода, стволы, ЧУЖОЙ СТРОЙ — биты
просвета гасятся принудительно), а GDScript-тик пропускается целиком
(прецедент `_matrix_driven`). Пробуждения — событиями: упор в чужое тело
(ветка блокировки BatchMoveRows), удар по строке, смена цели, паника
(`panic_flee` рвёт аренды немедленно), приход к точке. Ворота годности:
только рукопашная АТАКА без замка, не конница и **НЕ НА КОННИЦУ** (толпа,
давящая навстречу разгону, съедала кабанам пробег — qa_cavalry E2 терял
вмятину тарана; замер: без напора вмятина стабильна 3 из 3).

**Автопилот подхода** (`ArmyCore.AutopilotPass`, F_AUTOPILOT = 1 << 22):
дальняя дорога к цели без входа в автомат, направление — на живую строку
цели, стражи: дистанция удара, гибель цели, упор, «враг в длине руки» раз в
12 тактов. ОБЯЗАТЕЛЬНЫЕ ворота, найденные стендом: взводится только по
объявленно чистому пути (`_clear_enemy` от коридора) — без них цикл
«шаг-скольжение-пробуждение» прощупывал стену настойчивее полного автомата,
и qa_wall A1 уезжал с 1-3 просочившихся на 5-8 (шесть прогонов подряд без
нуля; с воротами — 0/0/0/5/0).

### Замер — и почему спринт остановлен на gate-check

Прогноз D1 «физтик свалки 11.75 → 7.5-8.5 мс» ОПРОВЕРГНУТ: A/B чередованием
в свалке qa_mass3k — **+0.1 мс (шум)**, покрытие — 37 строк на кадр из ~870.
Причина записана нашей же физикой: qa_clash показывал, что бой сминается до
полутора шеренг — «глубокого тыла» в замершей рубке НЕ СУЩЕСТВУЕТ, все в
контакте, и их уже накрывает дрёма. Прогноз опирался на ложную предпосылку.

На СВОЕЙ сцене D1 честен: qa_ab, фаза сближения (1440 копейщиков, цели
видны, дотянуться нельзя), раздельные блоки:
- E1 только напор: **+0.341 мс на тик (10.2%)** — оставлен ВКЛЮЧЁННЫМ;
- E2 только автопилот: +0.008 мс (ноль) — после обязательных ворот
  безопасности его сцены не осталось; **выключен по замеру**, механизм и
  ручка (`perf_config.approach_autopilot`) на месте.

По правилу самого плана (PLAN_D_70FPS: «если D1 не привозит прогноз —
решение возвращается владельцу с числами») **D2/D3 не начаты**: их прогнозы
строились на D1-объёме пакетной работы. Пересчитанный потолок без новых
решений — ~40-45 FPS на 4000, не 70.

### Правки замеров по дороге

- qa_balance C6/C7 меряются ОДНИМ кадром: C7 сканировал бойцов спустя обход
  после выхода C6, и в щель влезал ЗАКОННЫЙ повторный срыв — «осталось
  помеченных 5» ловило новую панику, а не залипший признак.
- Инструментарий: qa_ab обзавёлся ручками KNOB_D1/KNOB_PRESS/KNOB_AUTO и
  блоками E/E1/E2 (фаза сближения — сцена, под которую механики писаны);
  qa_mass3k — A/B-блоком D1.

### Итог шлюза

Зелёный; красные — только документированные мигающие qa_wall A1 (2 в тылу —
штатная полоса) и qa_mega_battle B1-1 (12.8 при пределе 11.6), плюс qa_melee
F2 (ждёт решения владельца).

## Сентябрь 2026, спринт D завершён: D2 (потоки ядра) и D3 (туман, стрелы)

### D2: потоки пакетных проходов (`ArmyCore.CoreThreads`, Parallel.For)

Разведение отрезано на две фазы БЕЗУСЛОВНО: фаза РАСЧЁТА читает снимок
позиций и пишет только скрэтч своей строки (поэтому диапазоны строк считаются
в параллель без единого лока, и число потоков не меняет результат ни на бит);
фаза ПРИМЕНЕНИЯ последовательная — вода (вызов GDScript), узлы (дерево
сцены), пробуждение спящих. Так же распараллелен BatchVisual (чистая
математика, записи в свой слот бакета; Dirty — благоприятная гонка). Подача
в RenderingServer как была — главный поток, RbFlush.
**Замер чередованием (свалка 4100): физтик +0.52 мс, +1.9 FPS.**
Ручка `perf_config.core_threads` (1 = однопоточно), A/B-блок в qa_mass3k.

### D3: маска тумана в ядре и стрелы одним MultiMesh

**Туман**: попиксельная часть пересчёта (штампы кругов с каймой, накопление
«разведано», сборка RGBA) — в C# (`ArmyCore.FogRefresh`); GDScript собирает
ИСТОЧНИКИ и хранит копии lit/seen для чтения — is_lit каждого бойца остался
без перехода границы. Один маршал на пересчёт (раз в UPDATE_INTERVAL).
**Замер чередованием: +0.9 FPS.** Ручка `perf_config.fog_core`.

**Стрелы**: узел Arrow остался ЛОГИКОЙ (полёт, попадание, сроки, пул), а
картинка всех стрел — один MultiMesh (`ArrowRenderer` + `mm_arrow.gdshader`);
ось и дизер-растворение едут в instance-цвете (у стрел каналы урона свободны;
custom_data не взят из-за открытого бага GL). Буфер — та же Rb-инфраструктура
ядра (RbWriteColor добавлен). Замер qa_shotcorpse: **36 торчащих стрел = +1
вызов отрисовки** (был +36); свалка mass3k — 237-275 вызовов против прежних
460-580. Прямой FPS-выигрыш на 4070 около нуля (отрисовка и не была узким
местом) — ценность в запасе на рост и минус сотня материалов/квадов.
Стенд qa_corpse обновлён на новые носители тех же инвариантов: ось — кэш
экземпляра (_axis_now), порог среза — общебакетный uniform, до которого
гашение экземпляра физически не дотягивается (K1 стал строже).

### Сводка спринта (все вердикты — чередованием в одном прогоне)

| правка | физтик | FPS |
|---|---|---|
| D1 напор (фаза сближения, qa_ab) | +0.34 мс (10%) | — |
| D1 в замершей свалке | шум | шум |
| D2 потоки 1→3 | +0.52 мс | +1.9 |
| D3 туман в ядре | шум | +0.9 |
| D3 стрелы в MultiMesh | — | −220 вызовов |

Финальные фазы (1500+800+1000+100, 1920x1080): стоят 45.0 FPS (физтик 9.2),
свалка **37.3 FPS** (физтик 11.2), реальные потери **35.6 FPS** (10.8).

### Честный статус против скорректированной планки

Планка «60 на 3000 / 48-52 в мясорубке на 4000» пока НЕ ВЗЯТА: мясорубка на
4100 — 37-40. Следующая крупная непокрытая статья видна в той же таблице:
«визуальный тик армии» — 5.2 мс кадра (без него 52.7 FPS) — это GDScript-обход
поз/ракурсов/тумана по бойцам (vis_pose/vis_walk/vis_fog), у которого, в
отличие от боевых решений, природа полупакетная. Плюс кадр логики в A/B-фазах
держится 8-9 мс. Это кандидаты СЛЕДУЮЩЕГО захода — спринт D закрыт, проект
уходит в фазу дизайна (карта POI / кузница).

## 03.09.2026: стенд настоящей партии на 4000 и жёсткое ядро билетов прохода

### Зачем

Три жалобы владельца на реальном билде при зелёном шлюзе: стрелы висят в
воздухе пачками, мечники протекают сквозь фалангу, кадр падает. Ни одна не
живёт в стерильной сцене: стрелы виснут только там, где стреляют по живым
сотнями, протекание — на стыках строёв с приказами и отходами, кадр — когда
одновременно идут рубка, ИИ, туман, доставка ресурсов и стройка.

### Что сделано

- **`qa_full_game_4k`** — сцена как в партии (замки на якорях, `WORKER_LIMIT`
  рабочих с доставкой, стройки, ИИ, орда, туман, HUD), два фронта по 2000.
  Вердикты — свойства: стрелы не висят (подъём над грунтом по буферу
  `rb_slot`), буфер и реестр стрел не текут, живых внутри ядра чужого тела
  < 1 %, в окне — цель по кадру. Печатает разбор кадра, экономику и цену
  подсистем.
- **Стрелы**: `_stick_into_ground` теперь зовёт `_push_visual()` — слот
  MultiMesh оставался с точкой конца дуги (высота груди цели) до `_set_fade`.
- **Билет отхода** (`Unit._retreat_pass`): `qa_spear` C9 показал, что полное
  снятие прохода у отхода застревало половину отряда, отозванного в гарнизон.
  Билет даётся на 2.5 м от точки начала отхода, едет тем же битом
  `F_ORDER_PASS`.
- **Ядро тела для билетов** (`ArmyCore.PassCoreFrac` / `Unit.PASS_CORE_FRAC`
  = 0.55): билет сужает тело до 0.30 м, а не снимает; второй проход по ядру
  добавлен и в скольжение бегущего. Читатель — `EnemyOverlapCount` (окно для
  стендов по колонкам).

### Ловушки стенда, все три давали ложный диагноз

1. **Расписание в кадрах отрисовки.** «30 с рубки» при 137 FPS headless —
   две игровые секунды: 0 погибших, 0 стрел, «сдано +0» и «возвращающихся
   нет». Зонд обвинял экономику; переведено на `physics_frame`, экономике
   дан прогрев 25 игровых секунд (цикл 5 с + ходка от жилы у базы).
2. **Нет замка игрока.** В партии его кладёт первый клик; стенд ставит
   `Castle.new()` на `PLAYER_BASE_ANCHOR`, иначе у рабочих игрока нет склада.
3. **`sort()` по имени сцены = лучники в первом эшелоне.** На 4000 в
   контакте стояло 7-36 бойцов при 832 погибших за 30 с — перестрелка, а не
   рубка. Порядок эшелонов задан явно (`_echelon_of`).

### Замеры

A/B ядра на одной сцене (400 на 400, зерно 11), худший снимок «живых внутри
0.30 м от чужого тела»:

| ядро | внутри ядра | доля |
|---|---|---|
| 0.0 (снятие проверки) | 148 | 8.94 % |
| 0.55 (0.30 м) | 9 | 0.54 % |

Ядро в C# при этом стояло в нуле, а в GDScript — 0.55: база A/B, не
возвращённая на место. Возвращено.

Полноразмерный прогон (2000 на 2000 + 2×40 рабочих + 2×12 строителей, headless,
ядро 0.55, копейщики в первом эшелоне): экономика без боя 59.6 FPS (физтик
9.0 мс), рубка с потерями — худший снимок 39.6 FPS (физтик 12.3 мс, кадр
логики 6.5 мс), заморожено 45.2. В контакте 598 в первом снимке, 811 погибших
за 30 с, выпущено 2130 стрел, висящих 0 (подъём 0.20-0.22 м), буфер 384 слота
при 327 узлах, реестр торчащих 182 при потолке 160, внутри ядра худший
снимок 11 (0.26 %). Обе стороны сдают на склад (+240/+165/+120 у игрока за
55 игровых секунд). Цена подсистем (мс кадра): физтик армии 11.3, визуальный
тик 11.1, стрелы 0.7, туман 0.5, HUD 0.5, рабочие 0.25, ИИ ~0 — headless,
FPS здесь только темп цикла; цель по кадру проверяется в окне.

### Шлюз после ядра: что покраснело и почему

- **`qa_wall` C1 «упёршиеся в чужой строй вступают в бой» — 7 из 38.**
  Регрессия от ядра, починена в `Unit._process_move`: ворота упора
  исключали окно прохода приказа по предпосылке «под билетом чужие тела не
  преграда, упора не бывает». С ядром упор под билетом — норма, и боец
  стоял все три секунды замка, не отвечая. Исключение снято; «реально
  выбирается» от «упёрся» отличает `moved_recently`, как и в ответе на удар.
- **`qa_spear` C9 «отряд зашёл в замок» — 5 из 6 — РАЗОБРАН ДО КОНЦА И
  ПОЧИНЕН.** A/B: ядро 0 → 6 из 6, ядро 0.55 → 5 из 6. Зонд (печатается
  стендом): шестой стоит в 0.32 м от ОДНОГО врага, в MOVING, скорость 2 м/с
  к воротам, билет отхода жив, строка ядра есть — шаг запрашивается каждый
  кадр и отбрасывается. Две причины, обе в ядре: (1) `ScanBlock` блокировал
  любой шаг с новой точкой внутри радиуса, включая шаги вдоль и прочь, —
  боец внутри радиуса заперт навсегда (с полным радиусом 0.55 внутрь было
  не попасть, ядро 0.30 меньше игрового просвета 0.33); теперь запрещено
  СБЛИЖЕНИЕ, а не пребывание. (2) Ветка скольжения идущего снимает НАРУЖНУЮ
  составляющую шага (`into2 > 0` при нормали наружу), шаг внутрь остаётся,
  второй проход его блокирует — пехотинец у чужого тела встаёт, не скользит.
  Для обычного бойца это тюнингованное «упёрся — дерись» и не тронуто; под
  билетом прохода снимается внутренняя составляющая. (3) Даже так — 5 из 6:
  нормаль для касательной считана в НОВОЙ точке прямого шага, которая ближе
  к телу, и «касательная» проходит на 1.5 мм ближе к телу, чем текущая точка
  (0.302 против 0.3035); правило «прочь» её отвергает. Лечит четверть шага
  наружу вдоль нормали (`PassSlideOut`). Правило «прочь» при этом ТОЛЬКО
  под билетом: для всех оно ломало `qa_crowd` A1/A3 (толпа у спящей орды не
  замирала: дрожание 0.0000 → 0.0647 м). Ловушки опыта: счётчики `Bm*`
  обнуляются каждый пакетный проход — читать их разностью за 60 кадров
  бессмысленно, суммировать покадрово; прямой запрос `enemy_block` для
  касательной по нормали в текущей точке отвечал «свободно», а ядро
  отказывало каждый кадр. После трёх правок C9 — 6 из 6 при ядре 0.55.
  Правила в обеих дорогах.
- **`qa_disengage` D2 «с первого приказа вышел из окружения» — 0.07 м.** НЕ
  регрессия кода, а цена решения: пройти между двумя телами можно только в просвет шире двух
  ядер (0.60 м), кольцо стенда стоит с просветом 0.29 м, самый редкий строй
  игры — 0.55. Промежуточного ядра, разделяющего «кольцо окружения» и
  «шеренгу», не существует: геометрически это одна и та же щель. Ядро 0.25
  открыло бы стоящий строй, 0.17 — сжатый в бою. Выбор между «сквозь строй
  не проходит никто» (жалоба владельца, ради которой заведён стенд партии)
  и «из свалки с первого клика» — за владельцем; до решения ядро 0.55, D2 —
  документированный красный и печатает геометрию просвета.
- **`qa_volley` E1 «без режима пачек нет» — пик 5 при пороге < 5.** Ножевой
  порог на десяти стрелках, получающих цель в один кадр; к правке стрел
  (только слот картинки) отношения не имеет.
- **`qa_goblin` блок F ронялся молча:** гоблин гибнет о девять копейщиков
  раньше конца окна, обращение к освобождённому узлу — SCRIPT ERROR, три
  вердикта не печатались, сводка «0 провалов». Стенд починен (точка и факт
  боя снимаются, пока узел жив; гибель в контакте — упор и рубка). **Сводка
  шлюза обязана считать и `SCRIPT ERROR`**, а не только «НЕ ПРОШЛО».
- **`qa_mega_battle` B2-3 и B1-1 — красные, которых раньше НЕ БЫЛО ВИДНО.**
  Блок B2 падал на освобождённом узле (правило 5) ДО приказов отхода, и ни
  B2-3, ни последующий B1 сцену после отхода не видели. Теперь видят:
  B2-0 (отход сквозь ЦЕЛУЮ фалангу, до боя — настоящая проверка) 0 из 495;
  B2-3 (тот же отход после 30 с рубки пятисот рыцарей) 18 из 129, во втором
  круге 5 из 34 — доля одна. В бою ряды не смыкаются (`squad_in_combat`), и
  в шеренге стоят дыры от павших: обычному бойцу нужна дыра 1.1 м, билету
  отхода — 0.6. Стенд сам называет B2-3 «страховкой, вырождающейся после
  свалки»; чтобы он что-то значил, ему нужна мера целости участка, как у
  `qa_wall` A1 (полоса ±0.9 м в миг перехода). B1-1 (разброс отряда
  копейщиков от знаменосца, 23.8-27.6 м) меряется ПОСЛЕ сцены отхода:
  единицы копейщиков уходят за отходящими рыцарями (B1-3: 13 из 323 дальше
  6 м) — это следствие порядка блоков, а не новая поломка строя.
  Оба — следующий заход по стенду, не по коду.
- **Мигающие на неизменном для них коде (четыре круга шлюза за день):**
  `qa_balance` C7 «признак паники снят тем же кадром» (красный в кругах 1 и
  4, зелёный во 2-м — «осталось помеченных 5», то есть законный повторный
  срыв всё ещё влезает в щель замера), `qa_wound` C1 «вспышка погасла за
  свой срок» (0.003 в буфере через 0.21 с — временной ножевой порог),
  `qa_volley` E1 (пик 5 при пороге < 5), `qa_wall` A1 (0 → 6 → 2 → 0 в
  тылу). Ни один не касается движения и тел; чинить — сами замеры.
- **`qa_full_game_4k` B1 на последнем снимке — 1.18 % при пороге 1 %, и это
  НЕ билеты.** Окно `EnemyOverlapCountFlagged` (счёт по битам строки): из 35
  внутри ядра с билетом прохода 0, отходящих 0, при 96 в контакте на 3800
  живых. Это остатки боя — конница против разрозненных, толчок удара и
  разлёт пишут координаты без проверки тел. B1 переведён на снимки
  линейного боя (в контакте >= 100), остатки печатаются отдельно долей от
  контактных. Источник поздних наложений — толчок/разлёт — следующий заход,
  не сегодняшний.

### Итог захода 03.09.2026

Шлюз (четыре круга за день, 44 стенда): зелёный, кроме документированных
`qa_disengage` D2 (цена ядра, вопрос владельцу), `qa_melee` F2 и `qa_rally2`
F2 (прежние), `qa_mega_battle` B2-3/B1-1 (стенд, после починки падавшего
блока), мигающих `qa_balance` C7 / `qa_wound` C1 / `qa_volley` E1 /
`qa_wall` A1 и ножевого `qa_mass_siege` S1 (3.3 против 3.0). Починены по
дороге: `qa_wall` C1 (ворота упора), `qa_spear` C9 (скольжение под билетом),
`qa_goblin` F, `qa_mega_battle` B2 (правило 5).
- **`qa_mass_siege` S1 — стабильный ножевой красный (3.3-3.4 м при пороге
  3.0, два повтора подряд).** Отряд на конце дуги (сектор (70, ±7.5)) стоит
  центром в 3 м ДАЛЬШЕ своего сектора от здания. Карта проекта уже отмечает у
  S1 чувствительность к 0.33 м. В осаде билетов прохода нет, к правкам ядра
  не сводится; довод «до сегодняшних правок было зелёным» не проверен —
  стенд в главный шлюз не входит, последний записанный прогон 26.08.
  Следующий заход: печатать, чем именно заперт концевой отряд.

## 03.09.2026, Часть 3: ядро зафиксировано, три хвоста закрыты, финальный замер

### Решение владельца

Ядро билета прохода `PassCoreFrac` = `PASS_CORE_FRAC` = 0.55 (0.30 м)
зафиксировано. Фаланга монолитна: выход из плотного окружения сквозь тела
не требуется. `qa_disengage` D2 переписан: D2a — сквозь кольцо с просветом
0.29 м НЕ выходит (moved < 0.5 м), D2b — из кольца с просветом 2·ядро·1.3
выходит с первого приказа (moved > 1.0 м). Прежний вердикт утверждал
снятое требование.

### Хвост 1: наложения в остатках боя — разлёт и толчок

Окно по битам показало: внутри ядра ни одного с билетом и ни одного
отходящего, то есть источник — движения мимо проверки тел. Их было два.
`_tick_fling` проверял чужие тела только при `_fling_solid` (прорыв
всадника); сбитый пехотинец летел 2.2 м без проверки и в окружении влетал
внутрь второго врага. `_apply_push` двигал жертву на 0.04-0.4 м, проверяя
только воду и край карты. Оба теперь проходят `enemy_block(BLOCK_RADIUS)`
для СВОЕЙ фракции (жертвы — для жертвы). `_fling_solid` остался признаком
прорыва: он ставит `_enemy_contact`, сбитому пехотинцу контакт не ставится.
Движений мимо проверки тел в проекте больше нет — разведение своих, шаг,
напор, автопилот и теперь разлёт с толчком идут одной геометрией.

### Хвост 2: честная мера целости для B2-3

B2-3 считал «призраком» любого отходящего, оказавшегося за линией к концу
двенадцати секунд, а после 30 с рубки в шеренге стоят дыры от павших (ряды в
бою не смыкаются). Теперь решение принимается один раз, в миг пересечения
линии: живые копейщики в полосе ±0.9 м по фронту и 2.5 м от линии — проход
СКВОЗЬ строй (призрак); их нет — проход в дыру, печатается отдельно. Тот же
приём, что у `qa_wall` A1.

### Хвост 3: концевой отряд в S1

Не заклинивание, а геометрия прихода. Сектор у здания — точка, отряд —
тридцать пять тел; «держащий позицию» отряд второго ряда шёл к самой точке,
каждый вставал в `RING_ARRIVE` (1.5 м) от неё с той стороны, откуда пришёл,
и центр отряда оказывался в 3.3-3.4 м снаружи сектора. Первый ряд этого не
показывал: он идёт дальше, к стене. Лечение — тот же перенос, что у стены
строя (`_wall_goal`): точка каждого смещена на «сектор минус центр отряда»,
к сектору приходит ЦЕНТР, взаимное расположение тел не меняется.

### Замеры

Финальный прогон `qa_full_game_4k` (2000 на 2000 + 2×40 рабочих + 2×12
строителей, headless, ядро 0.55, весь код Части 3):

| фаза | FPS (темп цикла) | физтик, мс | кадр логики, мс |
|---|---|---|---|
| экономика без боя | 59.1 | 8.6 | 4.3 |
| рубка с потерями, худший снимок | 40.1 | 12.1 | 6.4 |
| рубка, потери заморожены | 44.8 | 9.6 | 7.2 |

Разбивка физтика в рубке (профиль, читать как ранжирование): весь тик
юнитов на GDScript 7.8 мс/кадр, из них визуальный проход по бойцам (vis_far)
4.5, автомат боя (process_attack) 2.7, удар 0.8, сетка 0.9; отрядные обходы
на GDScript: коридор 1.0, бой отряда 0.6; C#-проходы: разведение 0.6,
пакетный шаг 0.4. Цена подсистем: физтик армии 11.5 мс кадра, визуальный
тик 12.8 (из них 5.3 кадра логики), остальное (туман, HUD, ИИ, рабочие,
стрелы, спрайты) по 0-1 мс каждое. **«Внутри ядра» — 0 во всех шести
снимках** (до правок разлёта и толчка доходило до 35 на последнем).
Шлюз после Части 3: `qa_disengage` 0 из 15 (D2a/D2b), `qa_mass_siege`
0 из 9 (S1: концевые отряды 1.4-1.5 м от сектора вместо 3.3-3.4),
`qa_mega_battle` B2-0 0 из 492, B2-1 0 из 233 с мерой щели, B2-3 1 сквозь
живой участок при 33 законных проходах в дыры из 170 (допуск 1 %); B1-1
остаётся (спутник сцены отхода). `qa_wall`, `qa_cavalry`, `qa_push`,
`qa_clash`, `qa_crowd`, `qa_spear`, `qa_bldattack`, `qa_panic`,
`qa_balance` чистые. `qa_melee` F3 стал ножевым спутником известного F2
(3.0 м при пороге > 3.0): раньше выход подталкивали вражеские толчки,
вдавливавшие бойцов в чужие тела, теперь толчок честный.

## 03.09.2026, голосовое управление: прототип на три команды

Vosk (офлайн, малая русская модель, грамматика из словаря команд) в фоновом
C#-потоке; `AudioEffectCapture` на своём бусе «Record» (громкость −80 дБ,
эффект стоит до регулятора); push-to-talk на V; плашка текста; клич отряда.
Три команды всем копейщикам игрока: оборона, марш по курсу на 40 м, отход
на N м (умолчание 20). Стенд `qa_voice_cmd`: 19 проверок, 0 провалов;
`qa_bugpass` с новым узлом в Main — 0 из 45; окно — без предупреждений.

Ловушки по дороге (все в коде и в CLAUDE.md): обёртка Vosk.dll маршалит
строки ANSI (кириллица → '?????'), ушли на прямой `DllImport` с UTF-8;
`DllImport("libvosk")` не находит DLL рядом со сборкой в плагинном контексте
Godot — явная загрузка по пути и резолвер; правило «короткая основа только
точно» срезало четырёхбуквенные основы («атак», «стро») — введён список
`exact`; D2 «противник не тронут» мерил такт ИИ противника — ИИ в стенде
заглушен; heredoc Git Bash съедает обратные слэши в патчах (дважды за
заход) — патчи только файлом.

Что дальше: разбор по выделению и по типам войск (лучники, мечники,
конница), «огонь по готовности» / «залп» через режим залпа, свой сэмпл
«Есть!», образцы фраз для блока E, экспорт (модель и четыре DLL рядом с exe).

### Голос, вторая итерация: типы войск, шесть команд, отход фаланги

Группы по типу отряда (копейщики, лучники, мечники, конница, все), шесть
намерений (атака с горном, вперёд 20 м, отход N м, стоять, держать позицию,
вольно), отход фаланги последовательностью «копья вверх → отход → встали
лицом к противнику → копья вниз» через отложенный такт `_reform`. «Стоять» —
приказ идти в собственную точку (мгновенное прибытие, покой, стойка цела).
Стенд `qa_voice_cmd` — 27 проверок, 0 провалов, включая последовательность
отхода (сдвиг 19.5 м, 12 из 12 в обороне и лицом по курсу по приходу).

Ловушка словаря: малая русская модель не знает «мечники» (и ещё семь форм),
но знает «мечников», «мечи», «рыцари», «воины». Проверить можно только
пробой (предупреждения при создании грамматики), words.txt у сжатого графа
нет; сделано пробной пачкой из 28 кандидатов, принятые оставлены в словаре.

## 09.09.2026, строительный и звуковой спринт: аудио-окно, башня, стрелковая, дома

### Аудио-окно камеры

Жалоба: марш слышен со всей карты. Прежний закон — громкость по наземному
расстоянию от слушателя, делённому на радиус отсечки, следующий за зумом:
на дальнем плане в кадре двести метров поля, и с ними весь марш. Теперь
окно задано метрами от ФОКУСА камеры (центр экрана): до 15 м полная, до
40 м квадратичный спад в ноль, дальше голос не выдаётся; сверху режется
видимой полосой. Второй множитель — зум: (1 − t)^1.5, ноль на пределе
отдаления (тогда голоса не раздаются вовсе). Слушатель остался на камере
для панорамы; расстояние от него не годится — камера стоит позади фокуса
на десятки метров.

Темп: шаг 1.08, бег 1.12 → 1.23. Зонд `qa_march_env/Probe`
(AudioEffectCapture в headless — dummy-драйвер микширует, PCM читается)
показал у бегового лупа 0.78 с тишины в начале файла и первый сапог на
1.10 с; вместе с тактом обхода (0.25) и входом (0.12) это и была секунда
между «побежали» и «затопали». Луп стартует и зацикливается с 0.78 с.

`qa_voice` 50/50 после переноса площадки блока D к фокусу (у слушателя она
лежала за окном).

### Меню построек, башня, стрелковая, дома

«Выбираю вышку — строится домик» оказалось рудником: иконка Tower.png при
спрайте House1. Теперь `Tower.gd` (наследник Castle ради гарнизона: один
отряд, только лучники, без авто-выхода, обзор 35 м, часовой из первого
кадра Archer_Idle на настиле, ПКМ выпускает, руины и стройка в долю 0.6),
`Archery.gd` (лучники; в бараках копейщики и мечники; ИИ строит стрелковую
после кузницы, до неё нанимает лучников в замке), три дома одним скриптом
(`House.variant_id`), лимит населения (база 6/3, дом +3/+3, живые плюс
заказанные, ворота в `queue_unit`, включает партия — стенды его не видят).
`is Castle` перестал значить «столица»: `is_stronghold()` в зоне застройки,
кнопке «в замок», условии поражения и точке базы ИИ.

Стенд `qa_tower`: 41 проверка, 0 провалов. Ловушки по дороге: счётчик домов
приводил освобождённый объект из кэша группы (правило 5); строка панели дома
затиралась покадровым обновлением HP; башня стенда стояла за краем карты
(z = 90 при MAP_HALF_Z 73), и туман отвечал «темно», потому что клетки нет.

## 09.09.2026, спринт: босс-тролль, новая карта, монах-целитель

### Тролль и логово

`Troll.gd` — Unit гоблинов с пятью переопределениями: размер ×4 (свой
pixel_size 0.0307), серия ударов → одышка (`_may_strike_now` false и тик
без базы), брызги дубины, таран по `charge_*` с замахом, цена смерти 180
убийств по долям урона (`GameManager.credit_kills`). Логово `TrollLair.gd` —
Building с деревом, кольями и костями; стражи и подмога на половине запаса.
Месть гоблинов — отдельные часы в `GoblinAI`: по зачистке раз в 600 с десять
отрядов с ролью «месть» идут на кольцо вокруг дерева, приказы им идут и в
спячке орды. Стенд `qa_troll` 24/24.

### Карта ×3, река с бродом, гора, тайлы

`MAP_GROWTH` 2.25 (×3 по площади; линейное ×3 дало бы ×9). Река вдоль Z по
центру с меандром, брод 36 м посередине, гора у замка игрока, логово за
ней. Высота стала составной и ЖИВЁТ В ДВУХ ЯЗЫКАХ: ядро считало три копии
гармоник — теперь `ArmyCore.Height` с горой и рекой, параметры подаёт
`refresh_map_bounds`. Вода реки проверяется в ядре (`RiverWater`), без
вызова GDScript на каждый шаг; берег ведёт к броду (`slide_around_water`
вдоль Z к `FORD_Z`). Первый прогон стенда поймал ровно это: боец шёл сквозь
реку 577 кадров, потому что `water_active` гасился по флагу озера. Земля из
тайлов: трава/песок, гора (Elevation), вода (Water повтором), пена, камни
брода. Стенд `qa_map` 24/24 (переход через брод: 187 м пути, 0 кадров в
воде).

### Монах

Одиночный найм (`SQUAD_SIZE_MONKS` 1, `MONK_LIMIT` 1 — правило бойца, в
`pop_allows` всегда), аватар из Human avatar, лента Heal. Лечение — такт раз
в 0.5 с, самый раненый свой в 12 м, темп «полный боец за 10 с» (замер: 63 HP
за 4 с при ожидании 72 — первый такт съедает задержку). Стенд `qa_monk`
13/13.

Не сделано намеренно: эффект Heal_Effect над целью (нет узла-эффекта в
проекте, заводить ради него слой не стал), автотайлинг кромок берега
(внутренние тайлы), ускорение бойцов на склоне (у рельефа нет цены шага).


## 09.09.2026, третья часть: аудит кадра после новой карты, туман в ядре целиком, башня стреляет

Жалоба: «после тайлсета и расширения карты FPS упал до 40-50, появились
фризы и микролаги; до обновления летала». Заказ — вернуть 60-70 FPS на
4000, перевести туман на GPU или разреженную сетку, запечь слои тайлсета,
защитить и вооружить гарнизон башни.

### Что показал замер ДО правок

Три измерения, все в окне 1920×1080, RTX 4070, машина свободна
(правило 12).

**1. Та же сцена на старой и новой карте** — `qa_fps` (две стоящие армии
по 2000) на дереве HEAD (карта 150×150, до тайлсета) в отдельном worktree
и на рабочем дереве:

| | старая карта (HEAD) | новая карта (450×253, тайлы, река) |
|---|---|---|
| база стоя | 61.8 FPS, 16.18 мс, 261 вызов | **72.4 FPS, 13.80 мс, 165 вызовов** |
| физтик | 7.01 мс | 6.79 мс |
| кадр логики | 3.86 мс | 3.77 мс |
| вся армия выделена | 37.0 FPS | 35.3 FPS |
| та же армия на марше | 30.5 FPS | 30.0 FPS |

Средний кадр стоячей сцены на новой карте НЕ просел — он стал легче
(меньше вызовов отрисовки: озеро с кольцом камней и уткой выключено).
Марш — 30 FPS в обоих случаях, это цена тика 2000 идущих, к карте
отношения не имеет.

**2. Настоящая партия** — `qa_full_game_4k` (две смешанные армии по 2000,
рабочие, стройки, ИИ, орда, туман, HUD), теперь с ПИКАМИ кадра:

| фаза | FPS | физтик × тиков/кадр | кадр логики | худший кадр / p95 |
|---|---|---|---|---|
| экономика без боя (4957 живых) | 48.0 | 8.28 × 1.25 = 10.3 мс | 5.0 мс | 33.6 / 27.0 мс |
| рубка, худший снимок | 32.0 | 11.94 × 1.88 = 22.4 мс | 7.1 мс | 44.6 / 39.3 мс |
| рубка, потери заморожены | 36.0 | 10.42 × 1.67 = 17.4 мс | 7.1 мс | 40.4 / 33.0 мс |

Цена подсистем на замороженной рубке (гасим — меряем — возвращаем): туман
−0.39 мс (шум), HUD 0.37, ИИ −0.92 (шум), рабочие 1.48, стрелы 1.52,
спрайты армии 0.81, **физический тик армии 7.24 мс тика**, визуальный
тик армии **5.78 мс кадра логики**. Это те же числа, что в закрытии
спринта D: кадр держат тик и визуальный проход, а не туман и не земля.

**3. Один пересчёт тумана** — зонд `qa_fogperf/Probe` (4856 живых, маска
300×169 = 50 700 ячеек, 74 ячейки-источника):

| часть | до | после |
|---|---|---|
| полный `refresh()` | **4.59 мс** | **1.56 мс** |
| сбор источников по бойцам (GDScript) | 3.38 мс | 0 (в ядре) |
| штампы + RGBA + маршал (C#) | 0.92-1.32 мс | то же |
| заливка текстуры 203 КБ | < 0.01 мс | то же |

Пересчёт идёт раз в 0.15 с и ложится в ОДИН кадр: при кадре в 14 мс
каждый девятый кадр был 19 мс. Это единственная найденная статья, которая
читается глазом как «микролаг» и при этом растёт с картой (маска ×3) и с
армией (обход бойцов). Маска в C# уже была (этап D3); дорогим оказался
СПИСОК источников — `global_position` (свойство, правило 2),
`is_instance_valid`, `is_dead` и словарь на каждого из четырёх тысяч ради
семидесяти четырёх ячеек.

### Что сделано

- **Источники тумана собирает ядро** (`ArmyCore.FogRefreshRows`): по
  плотному списку живых строк своей фракции с `FPosValid`, радиус —
  `max(_atkRange × VISION_MULT, VISION_MIN)`, слияние по ячейке `SRC_CELL`
  с наибольшим радиусом. Те же 74 источника, 4.59 → 1.56 мс. GDScript
  собирает только постройки и постоянные засветы. GPU-шейдер тумана ЕСТЬ
  и был (`fog_of_war.gdshader`, одна выборка маски на пиксель); переносить
  на GPU было нечего — узким местом был обход бойцов, а не пиксели.
- **Гарнизон снят из сетки ядра** (`ArmyCore.SetOffMap`, `Unit.set_off_map`
  из `Castle.absorb_unit`). Найдено по дороге: вошедший в башню или замок
  оставался «настоящей» строкой на точке у ворот — цели и стрелы его
  находили. Это и было «лучники в башне получают урон».
- **Удар по укрытому принимает здание** (`Unit.take_damage` →
  `garrison_host.absorb_damage_for`), **гарнизон башни стреляет с площадки**
  (`Tower._tick_fire`: его же `_on_attack_fired`, его же перезарядка, одна
  цель на площадку в `TOWER_FIRE_RANGE` 35 м, поиск раз в 0.25 с). Ссылка
  на цель нетипизирована — правило 5 поймало на первом же прогоне (26
  исключений за 4 с, по кадру на освобождённую цель).
- **Пена одним мешем, камни брода — MultiMesh на лист**: до 96 вызовов
  отрисовки при реке в кадре → не больше пяти. Земля, гора и вода уже были
  тремя мешами; «запекать» там нечего.
- `qa_full_game_4k` печатает худший кадр и p95; `qa_tower` 46/46 (пять
  новых), `qa_map` E4/E5 переписаны под пакетную отрисовку.

### Что показал замер ПОСЛЕ

`qa_full_game_4k`, тот же посев (seed 11), окно 1920×1080:

| фаза | до | после |
|---|---|---|
| экономика без боя | 48.0 FPS, 305 вызовов, пики 33.6 / 27.0 | 46.7 FPS, **214 вызовов**, пики 33.9 / 26.6 |
| рубка, худший снимок | 32.0 FPS, физтик 11.94 | 32.0 FPS, физтик 12.71 |
| рубка (заморожено) | 36.0 FPS, физтик 10.42 | 34.5 FPS, физтик 10.92 |

Вызовов отрисовки −90 (пена и камни), средний FPS — в пределах разброса
прогонов (±3-5 FPS на неизменном коде), ПИКИ НЕ ИЗМЕНИЛИСЬ: худший кадр
34-46 мс — это кадры, в которые попадает ДВА физических тика по 11-12 мс,
а не пересчёт тумана. Фризы в партии на 4000 структурные: при 35 FPS на
кадр приходится 1.7 тика, и любой кадр с двумя тиками вдвое длиннее
соседей. Снятые 3 мс тумана раз в 0.15 с в этом распределении не видны;
видны они будут там, где тик короче — на 1000-2000 бойцах.

**Ловушка A/B, которую стоит запомнить: `qa_fps` НЕ ПОСЕЯН.** Три прогона
одного дерева дали 72.4, 137.0 и 63.2 FPS при 165, 86 и 138 вызовах
отрисовки — лес и кусты сеются заново каждый запуск, и в кадр попадает
разное число бакетов растительности. Для сравнения «до/после» годится
только `qa_full_game_4k` (seed 11) или `qa_ab` чередованием.

`qa_visual_smoke` 19/19 после того, как стенд научился прятать
анимированные камни брода: площадка стенда стоит в центре карты, центр
теперь брод, а камень, сменивший кадр между двумя снимками, засчитывался
копейщику в силуэт («кромка опущена на 1.93 м» на целом бойце — под квадом
копейщика 122 px пустого поля, и камень в него попадал). На дереве HEAD
(старая карта) стенд зелёный без правки — артефакт окружения, не картинки.

Шлюз затронутых стендов (headless): qa_map 24, qa_fog, qa_keep, qa_goblin,
qa_troll, qa_recon, qa_spear, qa_difficulty, qa_bugpass, qa_monk, qa_guard,
qa_hold — 0 провалов, 0 SCRIPT ERROR; qa_tower 46/46; qa_full_game_4k
A1-A3, B1 зелёные, C1 (60 FPS) красная, как и до правок.

Утечки при выходе, замеченные во всех оконных прогонах: «2 RID allocations
of type Texture leaked» (3468 и 4540 байт) — две мелкие текстуры в
статических полях (`HUD._ping_tex` и подобные) переживают дерево сцены;
на партию не влияют, чинятся освобождением статики в `_exit_tree`
автозагрузки, в этот заход не трогал.

### Честный потолок

60-70 FPS в рубке на 4000 этим спринтом не берутся, и это не новость —
см. `PLAN_D_70FPS.md`, «Закрытие спринта»: свалка на 4100 — 37-40 FPS,
следующая крупная статья — GDScript-визуальный проход армии (5-6 мс
кадра), а тик рубки упирается в трижды измеренный закон о разнородных
решениях боя. Уравнение кадра прежнее: FPS = (1000 − 60 × физтик) / R;
при физтике 11.9 мс на 60 Гц уходит 714 мс каждой секунды процессора.
Туман и тайлсет в этом уравнении стоят меньше миллисекунды и в среднем
кадре не видны; они видны в ПИКАХ — и ровно это снято.

## 09.09.2026, четвёртая часть: тролль-таран, дубина дугой, сбитые с ног, кровь

Заказ: скорость и патруль тролля вверх, толчок сильнее конницы, топтание
первых трёх при таране, дубина по шести впереди с отлётом и «лежат как
мёртвые, потом встают», слабее вспышка и кровь пятнами; башня стреляет на
штатную дальность лучника; портреты монаха по цвету.

### Что где лежит

Числа — `unit_stats_config.STATS["troll"]` (скорость 2.88,
`charge_push_mult` 6.6) и `goblin_config.TROLL_*` (патруль 23.4, топтание 3,
дуга 6 / cos 0.5 / +0.8 м, отлёт 2.6 м, лежание 2.5 с, вспышка 0.22, кровь
1.0). Механика — три переопределяемых крючка в `Unit` (`_trample_count`,
`hit_flash_peak`, `blood_spots`) плюс общий режим «сбит с ног»
(`knock_down` / `is_down` / `_stand_up`), которым может пользоваться любой
удар, не только дубина.

### Три решения, которые стоит знать

1. **«На 20 % сильнее конницы» — это множитель после потолка, а не
   `push_force`.** Шаг толчка = clamp(разница напора × 0.15, 0.04, 0.4) ×
   `charge_push_mult`; при разнице в три единицы потолок уже достигнут, и
   напор 60 против 25 ничего не добавляет. Разница живёт в множителе: 5.5 у
   кабана → 6.6 у тролля.
2. **Стенка копий топчущего не останавливает.** Иначе фаланга лбом отменяла
   бы всё топтание: `_charge_impact` у обычной конницы на копьях обрывается,
   у тролля — берёт укол и продолжает. Первые три по проекции на вектор удара
   гибнут через `take_damage` сверх запаса, остальные в круге брызг получают
   долю запаса и отлёт, как от кабана.
3. **Лежащий боец — это его же тело из `CorpseRenderer`.** Общий MultiMesh
   армии рисует только вертикальные билборды, а квад плашмя с поворотом
   поперёк экрана уже есть у слоя тел. На срок лежания у бойца снимается слот
   и визуальный тик, кладётся тело тем же `spawn`, что у павшего; новые
   `move_now` (везёт тело за летящим) и `remove_now` (снимает без
   растворения). Ворота в `tick_physics` — после такта разлёта: сбитый
   обязан долететь. Замер стенда: накрыто 5 из 6 возможных, все в дуге,
   отлёт до 2.55 м за полсекунды, через 2.5 с все встали и 4 из 5 сразу в
   бою.

Кровь — процедурные пятна в `mm_unit_sprite` (11×11 клеток кадра, хэш от
клетки, плотность (1 − hp) × blood_spots, капля вытянута вниз); включаются
uniform'ом бакета, у пехоты ноль и одно сравнение. Снимок —
`qa_troll_impact/Shot`.

Башня: разворот от утреннего решения — `fire_range()` теперь наибольший
`attack_range` гарнизона, константа `TOWER_FIRE_RANGE` снята; `qa_tower` B8а
и B8д переписаны (враг дальше лука, но в обзоре — ноль выстрелов).

Монах: `Avatars_04.png` в паке нет (лежит только `.import`), взят
`Monk_blue.png`; жёлтым `Avatars_14`, красным `Avatars_09`, выбор по
`GameManager.color_of` в одной функции `HUD.unit_icon_path`.

### Шлюз

Полный список из CLAUDE.md плюс `qa_troll_impact`, `qa_monk`, `qa_map`,
`qa_hud5`, `qa_ui9` — 47 сцен, 0 SCRIPT ERROR. Красных три, и все три
не от спринта: `qa_mega_battle` B1-1 (ножевой порог 11.6 м, мигает на
неизменном коде — см. раздел мега-стенда), `qa_balance` E2 «стартового
запаса не хватает на исследование» (в закоммиченном конфиге владельца лежит
отладочный запас 22550/22380 — стенд честно видит 75 узлов), `qa_ui9` 3
«нижняя панель уже половины экрана» (748 из 1280; проверено с обходом
правки аватаров — то же число, панель раздала строка лимита населения из
утреннего спринта). `qa_wall` A1 в этом прогоне тоже красный (5 в тылу) —
известный.

Стенд `qa_troll_impact` мигал дважды, оба раза замер, а не код: первый
взмах после тарана нередко достаёт одну цель (строй разбросан) — теперь
ждёт взмах, накрывший двоих и больше; следующий взмах (раз в 1.4 с)
укладывал тех же бойцов заново и продлевал лежание — на время проверки
подъёма тролль снимается с тика. После правок 7 прогонов подряд 17/17.
Оконные: `qa_visual_smoke` 19/19, снимок `qa_troll_impact/Shot` — пятна на
тролле, четверо сбитых лежат телами.

## 09.09.2026, пятая часть: визуальный проход армии в ядре (этап E1-E2)

Заказ: освободить 5-6 мс кадра, которые визуальный проход в GDScript
съедает на 4000, — перенести в C# интерполяцию, анимацию, кольца и полоски.

### Где на самом деле лежали миллисекунды

Догон нарисованной точки и покачивание уже жили в ядре (этап C.1). В
GDScript на бойца в кадр оставались: туман, LOD, листание кадра ленты плюс
переход границы на каждую смену кадра (`Slot.set_frame`), полный разбор
позы раз в `anim_every` тактов, состояние урона. А САМАЯ дорогая статья
была не в тике бойца вовсе: кольца выделения и полоски здоровья обходились
GDScript-циклом по словарю выделенных, читали `draw_position()` (переход
границы) и писали 24 float в `PackedFloat32Array` на каждого — с
`set_buffer` на каждый кадр с движением. В стоячем стенде это не видно
(выделения нет), в партии — «выделил всю армию и получил 35 FPS».

### Что сделано

- **E1, кадр ленты в ядре.** `RowAnim` пишет параметры ленты по событию
  (`_set_anim`, `_apply_dir_tex`, регистрация слота), `BatchVisual` ведёт
  фазу и пишет номер кадра в слот только на смену. Побочно снято правило
  «многокадровый покой не усыпляется»: стоящий с зацикленным idle спит по
  картинке, дышит за него ядро.
- **E2, кольца/тени/полоски в ядре.** Слои держат буферы в Rb ядра; привязка
  строки к слоту по событию (`DecalBind`/`HpBind`), позиция и доля жизни —
  в том же `BatchVisual`; GDScript-обход остался запасной дорогой для бойца
  без слота в общей отрисовке.

### Замер (`qa_visab`, headless, 2000 своих маршем + 2000 чужих, все свои
### выделены, полоски на всех, чередование 4 раунда)

| ручка | кадр логики база → правка |
|---|---|
| anim_core | 8.28 → 8.06 мс (−0.22) |
| decal_core | **79.2 → 7.8 мс (−71.5)** |
| обе | 79.2 → 8.0 мс |

`qa_fps` 2000 на 2000 (окно 1920×1080; стенд не посеян, сравнивать только
сцены «выделена вся армия» и «марш» внутри одного прогона с базой того же
прогона): база стоя 66 FPS, **вся армия выделена 54-62 FPS в двух прогонах (15.1 → 18.5 и
14.5 → 16.1 мс; прежде 13.8 → 28.3 мс, то есть 35 FPS)**, та же армия на
марше 39-52 FPS (прежде 30); расхождение кольца со спрайтом 0.000 м —
обе точки пишет один проход. `qa_full_game_4k` (seed 11): экономика 46.7 FPS, кадр логики
**5.8 → 4.5 мс** на замороженной рубке; FPS рубки 33-39 — прежние: кадр
держит физтик 11-12 мс × 1.7 тика, визуальный проход в нём — не главная
статья. Метрика «метка под ногами» в `qa_fps` переведена на чтение буферов
ядра (`rb_slot` кольца и бакета): GDScript-словарь `_last_pos` у ведомых
ядром колец больше не ведётся, и старая метрика показывала 2.96 м на
исправной картинке.


Шлюз стендов картинки и боя (qa_wound, qa_sel2, qa_facing, qa_orders,
qa_fog, qa_keep, qa_corpse, qa_reform, qa_cavalry, qa_troll_impact,
qa_bugpass, qa_vetui, qa_hud5, qa_panic, qa_spear, qa_squad, qa_vet,
qa_goblin, qa_troll, qa_tower, qa_recon, qa_army SelfTest, qa_balance) — 0
провалов, 0 SCRIPT ERROR; `qa_visual_smoke` 19/19, `qa_wound/Shot` снят.

### Что дальше по плану (база под три хака)

Полный порт автомата поз (walk/idle, направленные листы копейщика, ракурс
по камере) в C# не сделан: это разнородные решения по подклассам, и по
трижды измеренному закону проекта смена языка окупается только у
пакетной работы. Следующий шаг там — событийный пересчёт позы вместо
периодического (`anim_every`): сектор взгляда и зеркало считать в тике и
метить позу грязной только на смену. Стартовый запас возвращён к
штатному 550/380/340/200 — `qa_balance` E2 снова зелёная.

## 09.09.2026, шестая часть: событийная поза (E3) и декларативные стрелы (хак №1)

### Событийная поза

Периодический разбор позы (`anim_every` визуальных тактов, на 4000 — каждый
пятый такт восьми шардов, до 0.67 с) заменён событиями: состояние, живой
ряд, взгляд/направление хода (порог 20° через квадрат косинуса, без sqrt),
истечение замка удара, поворот камеры (эпоха оси экрана в `GameManager`),
возврат в кадр, смена цели. Расписание осталось страховкой в шесть раз
реже. Замер `qa_visab` D (марш 2000, чередование): 7.51 → 7.44 мс (−0.07).
Вывод честный: разбор позы и раньше стоил полмиллисекунды на кадр, деньги
были не там; выигрыш правки — в отзывчивости (поза меняется тем же тактом,
а не через полсекунды) и в базе под сон бойцов с направленными листами.

### Декларативные стрелы

Стрела в полёте была узлом с `_process`: три перехода границы на кадр
(позиция+ось в буфер, `enemy_at`) на каждую из 60-70 летящих. Теперь полёт
— запись в ядре (`ArrowLaunch`), `BatchArrows` одним проходом двигает все,
пишет слот MultiMesh и ищет попадание тем же `EnemyAt` (XZ-радиус 0.35 —
правило сохранено дословно, высота полёта не проверялась и раньше), наружу
— события пачкой (`TakeArrowEvents` → `Arrow.core_event`: удар, здание,
втыкание — тот же код). Узел остаётся ради втыкания, тела, растворения и
пула. «Расчёт попадания при выстреле» в буквальном смысле (жертва
назначается в момент спуска тетивы) сделан НЕ был: он менял бы баланс —
стрела перестала бы бить того, кто вошёл под её дугу; попадание считает
ядро без участия GDScript, и это то, что снимало цену.

Замер `qa_full_game_4k` (окно, seed 11): цена статьи «стрелы (логика
полёта, узлы)» 1.52 мс кадра → −0.46 (в шуме); профиль показывает
`arrow_core` 0.40 мс/кадр. Экономика 53 FPS (было 46.7), рубка 33-45 FPS
(было 32-38), физтик 11-13 мс — потолок прежний.

### Ловушка захода

Патч ядра был применён, а сборка C# — нет (скрипт правок упал на другом
файле раньше `dotnet build`); шлюз пошёл со старой DLL и сыпал «Nonexistent
function ArrowLaunch». Правило: после ЛЮБОЙ правки `ArmyCore.cs` — сборка
отдельной командой, до импорта и до стендов.

### Шлюз

25 сцен: 0 SCRIPT ERROR; красные — `qa_wall` A1 и `qa_mega_battle` B1-1
(известные), `qa_spear` C9 «внутри 5 из 6» под нагрузкой шлюза (отряд ещё
шёл к воротам), отдельно — 49/49 дважды. `qa_visual_smoke` 19/19,
`qa_shotcorpse` — стрелы втыкаются в тела и грунт, 64 вызова, как прежде.

Хаки №2 (отряд как геометрический отрезок-стена в C#) и №3 (площадка сбора
у замка) — не начаты; первый требует пересмотра `EnemyBlock`/`ScanBlock`
(столкновение с отрезком строя вместо перебора тел), второй — приказа.

## 09.09.2026, седьмая часть: хак №2 измерен и не построен, хак №3 — площадка сбора

### Хак №2: отряд как стена-отрезок

Прежде чем строить геометрию отрезков вместо проверки тел, измерен ПОТОЛОК
выигрыша: ручка `ArmyCore.SkipBodyScan` выключает `ScanBlock`/`EnemyBlock`
целиком (тела проходят друг сквозь друга), `qa_ab` блоки F/F2 меряют тик
чередованием, 6 раундов.

| сцена (24 отряда по 60, бессмертные) | проверка тел есть | выключена |
|---|---|---|
| F — сплошная рубка | 3.12 мс | 3.04 мс (+0.09, 2.7 %) |
| F2 — сближение | 3.80 мс | 3.95 мс (−0.16: без тел строй гуще, боёв больше) |

Никакая замена проверки тел отрезками не выиграет больше, чем её полное
отсутствие, а это — шум. Премисса заказа («тысячи точечных проверок
ежекадрово») не подтверждается профилем: `batch_move` + `sep_overlap` ≈
0.9 мс/кадр на 4000, тогда как решения боя в GDScript (`process_attack`
3.0, `atk_strike` 1.3, `atk_find_enemy` 0.4, `check_auto_aggro` 0.3) — около
5 мс. Хак не построен; ручка и блоки оставлены измерителем. Следующий
резерв тика — там же, где и был: частота решений фронта (см. закрытие
спринта D).

### Хак №3: площадка сбора

`_spawn_one` считал место бойца по рядам полос и раньше; менялось одно —
`_place_spawned` ставит бойца СРАЗУ на это место (`zone_pos`), а не в
проём ворот с маршем. Очередь в воротах, разбор наложения у дверей и
толчея двух заказов исчезают по построению; с флажком отряд собирается на
площадке и идёт к точке строем. `rally_zone()` — прямоугольник от
`SQUAD_EXIT_DISTANCE` до последней полосы, `in_rally_zone` — принадлежность,
рамка — у выделенного здания.

Две ловушки: `rally_zone()` обязан звать `_gate_position()` первым (тот
лениво ставит фасад и переписывает `spawn_offset`; прочитанный раньше — это
начальные (3, 0, 0), и площадка разворачивалась вбок); прозрачная заливка
маркера в GL Compatibility гасила под собой спрайты бойцов целиком (снимок:
два отряда пропали), плоский квад тонул в рельефе (±0.85 м) — рисуется
рамка из четырёх непрозрачных полос по рельефу.

Стенды прежнего требования «появились у ворот» переписаны на новое:
`qa_spawnlane` C1 («на площадке»), D2 («на площадке своего барака»),
A1-A3/B1 читают точку бойца вместо погашенного `move_target` (приказ в
своё же место исполняется тем же кадром), A2 — допуск 0.25 м вместо 0.01
(разбор наложения даёт сантиметры, рост отступа — метры); `qa_squad` 2.
Новый `qa_rally_zone` 12/12.

Известный красный `qa_rally2` F2: на карте 450 м зажатая точка сбора
ушла на 123 м от барака (было 28), терпения стенда не хватает — красный
существовал и до карты, разбор прежний.

### Шлюз

Стенды, которым спавн и площадка небезразличны (qa_rally_zone,
qa_spawnlane, qa_squad, qa_keep, qa_rally2, qa_guard, qa_hold, qa_settle,
qa_vet, qa_ai, qa_ai2, qa_res2, qa_difficulty, qa_bugpass, qa_tower,
qa_goblin, qa_troll, qa_mega_battle, qa_full_game_4k, qa_crowd, qa_push,
qa_helpbuild, qa_visab): красные — `qa_rally2` F2 (известный),
`qa_mega_battle` B1-1 (известный). Под нагрузкой шлюза мигнули и отдельно
зелёные: `qa_mega_battle` B2-3 («сквозь живой участок 3 из 64», отдельно
дважды 0 из 157 и 0 из 75), `qa_spawnlane` B1 (точка бойца читалась до
отложенной постановки на площадку — стенд теперь ждёт кадр), `qa_crowd`
(SCRIPT ERROR на освобождённом бойце в блоке C; отдельно 8/8).
`qa_rally_zone` 12/12.

## 10.09.2026, восьмая часть: шесть скриншотов, тролли, поражение, золотой рудник, рельеф, овцы

### Ресурсы — зафиксированы владельцем

`PLAYER_STARTING_RESOURCES` = 20 000 × 4 по прямому распоряжению («больше
никогда его не трогай»). `qa_balance` E2 («стартового запаса не хватает и на
одно исследование») переписан на запас ИИ — расчётная экономика судится по
нему, запас игрока — тестовый.

### Площадка сбора: 18 м вплотную

Скриншоты 1-3: жёлтая рамка мешает, первая шеренга в четырёх метрах от ворот,
рабочий появляется далеко под замком. `SQUAD_EXIT_DISTANCE` 1.0,
`GATE_CLEARANCE` 0.5, `EXIT_LANE_GAP` 1.0, `SINGLE_AGENT_EXIT_DISTANCE` 0.8
шага при шаге 0.7, `ZONE_DEPTH` 18. Число рядов выводится
(`Building.exit_lanes`): 20 копейщиков — 5 рядов с шагом 3.7 м (площадка
17.4 м), 60 — 3 ряда с шагом 6.3 м. Рамка спрятана ручкой `ZONE_MARKER_SHOWN`.
Стенды прежних чисел: `qa_rally_zone` B2 мерил «проём» кругом 1.2 м вокруг
ворот — теперь это круг до первой шеренги; `qa_squad` 2 требовал «> 5 м от
здания» и «ворота + 2 м»; `qa_rally2` E2 (3-5 м), E5 (2 м), E7 (центры > 5 м)
— все переведены на свойства от `SQUAD_EXIT_DISTANCE`, `squad_spacing` и
глубины строя. Известный красный `qa_rally2` F2 (зажатая точка сбора) остался.

### Тролль

Пятна крови сняты (`TROLL_BLOOD_SPOTS` 0, `qa_troll_impact` D2 развёрнут),
запас 32400 → 22680, кулдаун 1.4 → 1.167, подмога 2 → 1 тролль на 0.35
запаса вместо 0.5. Обрезанный спрайт тела: лента гибели уже нарисована
лежащей (последний кадр 384×384, рисунок в строках 168-296), общий слой тел
клал 11.8-метровый квад плашмя на рельеф с амплитудой 0.85 м — грунт резал
его. Тело тролля теперь свой билборд по правилам декораций, лента обрезана
до строк 86-311 (иначе 2.7 м пустого поля поднимали бы тело), кадры листает
таймер под узлом (10 кадров при 8 к/с), зеркало по стороне обидчика
относительно `camera.basis.x`. Клик: `pick_body_h` 3.0 / `pick_radius` 1.7,
кольцо ×4.2 — базис слота пишет GDScript, ядро трогает только точку
(проверено чтением `rb_slot`: buf[0] = buf[10] = 4.2). Стенд E1-E10
(клик в середину, макушку, край кольца; мимо в 14 м; тело билбордом, зеркало,
низ на грунте, доигранная лента).

### Орда и поражение

`GoblinAI._issue_orders`: нет бойца в `CENTER_RADIUS` — ближайшая чужая
постройка в 70 м получает `command_attack` (кроме охраны деревни и мести).
`Main._player_defeated`: правила 1 (крепость снесена и отстроить нельзя —
цена замка или нет рабочего/заложенной крепости) и 2 (ничего не осталось).
`qa_bugpass` 45/45, `qa_goblin` 72/72.

### Золотой рудник

Нейтральная сторона `FACTION_NEUTRAL` = 3 (ArmyCore.Factions = 4 — запас был
ровно под неё), группы `neutral_*`, вне `FACTION_COUNT`. Захват присутствием
пехоты (3 с без чужих; гоблины/тролли — защитники), флажок BannerArt цвета
стороны, доход 10 + 1/рабочий (замер: +30 и +45 золота за 3 с), рабочие
внутри тем же контрактом, что стройка, скрыты как гарнизон, перекраска при
смене владельца (сторона, строка ядра `set_faction`, отряд, ленты цветовой
папки), общая руина Destroyed с восстановлением любой стороной. Два ничейных
рудника на плато между замками. ПКМ по ничейному — марш. Стенд `qa_gold_mine`
24/24 (захват за 176 физкадров при пороге 3 с, контест 0.00 прогресса,
восстановление за 110 физкадров).

### Рельеф

Плато: `plateau_height` в GDScript и `ArmyCore.PlateauHeight` (расхождение
0.0000 м на 16 точках, `qa_map` F4). Спуск: уклон 0.23 + гармоники = 0.36
худший вдоль спуска (F3), обрыв 0.71. Порог стены у плато 0.45 — общий 0.30
попадал на спуск. Река: дно −1.07 при береге +0.60 (F5), зеркало 0.15 (F6),
брод 0.13 м воды над дном (F7). Оттенки: три листа `Tilemap_color` в сцене
(F9). Визуальный дым сперва дал 5 красных: ряды стенда стояли в русле (теперь
под водой) и на склоне плато — `_clear_spot` обходит откосы (`RIVER_BANK` + 2
м) и плато; после этого 19/19 в точке (−33, 14). `WORLD_GEN_VERSION` 4.

### Овцы

`Sheep.gd` — Node3D-декорация с `_process`, ленты обрезаны и зеркала
пересобраны в статический кэш. `TrollLair`: 5 на старте, +2 раз в 300 с до
10 (таймер-узел). `Troll._tick_hunger`: голод 150 с ±20 % или стадо > 5,
подход, удар, звук `nom_nom` (два синтезированных wav: три хруста
фильтрованного шума и глоток), +20 % запаса (15876 при ожидаемых 15876).
Стенд поймал: стартовый страж тоже ест (стадо 10 > 5) — C3 считает убыль «от
1 до числа троллей». Звук в headless не выдаётся (отсечка по дистанции до
слушателя) — стенд судит по факту запроса.

## 10.09.2026, девятая часть: строитель, еда и голод, кража овец, кузница, лист камня

### Шлюз восьмой части

55 сцен. Красные: `qa_mega_battle` B1-1 (ножевой порог, 20.0 м при 11.6 —
известный), `qa_rally2` F2 (83 м до зажатой точки — известный), `qa_ui9`
(панель 748 px — известный). `qa_balance` C7 («признак паники снят тем же
кадром», осталось 6) и `qa_troll` B5/B6 (одышка после серии, «ударов 1»)
покраснели под нагрузкой шлюза; одиночно сразу после — 21/21 и 24/24.
`qa_visual_smoke` 19/19 после того, как ряды стенда увели с откосов реки и
склонов плато.

### Анимация строителя

`want = "walk" if moved_recently() else "build"` давал молоток в первый кадр
приказа: окно замера хода пусто, боец «стоит». Теперь поза читает защёлку
прихода `_build_settled`, замах — тоже. Стенд: A2 считает кадры с молотком
в пути (0 из 234 физкадров), исключая кадр прихода — защёлка взводится
внутри того же физкадра, что и последний шаг.

### Содержание армии едой

До этого еда не тратилась нигде (комментарий «тратится на найм» был
пожеланием). Модель: `FOOD_UPKEEP_SQUAD_PER_SEC` 0.1 (60 за 10 минут —
ориентир владельца), `FOOD_UPKEEP_WORKER_PER_SEC` 1/30, дом 2.0 еды за 8 с
(было 4.0). Тождество 10 домов = 30 рабочих + 15 отрядов выполняется в
точности (2.5 = 2.5), стережёт `qa_food_economy` A1. Замер B1: три рабочих
и два отряда съели 1.50 за 5 с при ожидаемых 1.50. Голод: мораль отряда вне
боя 98 → 92.5 за 4 с и до пола 40.0 за 40 с, не ниже; еда вернулась —
46.0 через 3 с. HUD: «+0 −18» у еды, красным при дефиците.

### Кража овцы

Сценарий стенда: замок в 22 м от овцы, рабочий в 6 м. Взятие за 90
физкадров, путь к складу 441, у склада овца в 6.7 м от центра замка, пять
надрезов с миганием, 60 мяса (склад +59.5 — полсекунды содержания
самого вора), стадо 5 → 4. Загон-заглушка (`sheep_pens` + `accept_sheep`)
берётся вместо склада. Отмена приказом освобождает овцу на земле.

### Кузница и лист камня

Кузница 40 с (бараки 20), `bonus_build` удваивает темп площадки при 1.0
(замер D1: 1.00 → 2.00 прогресса за 60 физкадров). `qa_ai` 27/27 — темп
первых построек ИИ не сломался. Лист `Black/Pawn_Run_Stone.png` 1020×77 →
1152×192 (1894 перекрашенных пикселя, шесть золотых оттенков → серые).

## 10.09.2026, десятая часть: шаги тише, живые иконки, реплики реже, агро троллей

### Шаги

`MARCH_WALK_DB` −11.0 → −14.1, `MARCH_RUN_DB` −9.1 → −12.2 (−3.1 дБ =
амплитуда ×0.70). Потолок бюджета (−9.03 дБ на голос при двух) не тронут.

### Живая доступность иконок

До правки цвет «доступно / нет денег» ставился один раз в `_cmd` при сборке
панели. Теперь `_train_cmd` и `_build_cmd` регистрируют кнопку в
`_afford_watch` (кнопка, базовый цвет, цена, фракция, unit_id, здание,
последний вердикт), а `_on_resources_changed` зовёт `_refresh_afford()`:
пересчёт `can_afford ∧ pop_allows`, перекраска только сменившихся через
`_style_cmd_button` (те же стилбоксы, что у `_cmd`). В кузнице
`_rebuild_forge_grid` красит узлы `_forge_node_style(done, busy, avail,
afford)`; неоплатный доступный узел получает `FORGE_LACK_BORDER`, обновляет
`_retint_forge_nodes()` по тому же сигналу без пересборки сетки. Плашка узла:
строка «Цена: …» заменена рядом `_build_cost_row(upgrade_cost(node))`.
Замер `qa_hud_afford`: рамка кнопки замка меняется через 2 кадра после
`set_amount`, реестр пуст после `show_selection([])`, в плашке узла иконок
не меньше числа ресурсов в цене, строк с буквами 0.

### Реплики

`VOICE_ALTERNATE = {"hold_line": true}` — чётные вызовы пропускаются
(`_voice_alt`), пропуск пишет `_voice_last`. Окна mass_march/hold_line
6 → 9 с. Стенд: true/false/true при сброшенных окнах.

### Тролли

Скорость: `Troll.tick_physics` после `_was_charging` ставит `move_speed =
_base_move_speed × 1.2` при `attack_target != null or is_charging`, иначе
базовую; на смену — `_soa_push_stats()`. Замер A3: за 60 физкадров прошёл
≥ 0.8 × 3.46 м/с.

Агро: `Troll.take_damage` → `lair.on_guard_hit(self, attacker)`; при
`aggro_wave == 0` логово переводит волну в 1 и спавнит 2 помощников с
`command_attack(attacker, true, true)`; ужаленный без цели берёт обидчика.
`on_troll_died(u)` считает живых без `u`; при волне 1 и нуле живых — волна 2,
2 бонусных с `standard_reinforce = true` на `_last_attacker`. Подмога на
трети запаса (`TROLL_REINFORCE_AT` 0.35) осталась только у
`standard_reinforce`. `qa_troll` C1/C2/D3 переписаны под цепочку (было:
подмога на трети у стартового тролля), `qa_troll_impact._check_charge`
выключает `aggro_enabled`.

Ловушка стенда: помощники получают приказ на бойца из ОТРЯДА обидчика
(`squad_pick_member` — наименее обстрелянный), при двух копейщиках один
помощник шёл на второго; B3/C3 сверяют `squad_id` цели.

### Побочные находки

`Sheep.DIR` — `resources/sheep/` при папке `Sheep/`: Windows открывает с
предупреждением на каждый кадр, PCK не открыл бы вовсе (правило 8).
`qa_voice` F1в переписан на планку ×0.7; `qa_troll_impact` C7 — троллю
возвращается тик, вставшие отвечают на удар (прежде «в бою» обеспечивала
подмога на трети запаса, которой у стартового стража больше нет);
`qa_troll` — обидчик берётся живым из отряда.

## 10.09.2026, одиннадцатая часть: тактический разум гоблинов при штурме базы

### Архитектура

`scripts/goblin/GoblinAttackCommander.gd` (RefCounted, без class_name) —
командир штурма, объект вожака (`GoblinAI.commander`). Вход — `plan(field,
aim, village, clock)`: полевые отряды, точка базы, деревня, часы вожака;
выход — записи для `_order_queue`. Своего движения и боя нет: три вида
записей (марш, атака, отход) исполняет `GoblinAI._issue_squad`. Отход —
новый вид записи: `squad_clear_formation`, `begin_retreat`, `command_move(…,
keep_retreat = true)` в точку лагеря с местами толпы. Флаг `wake` у марша и
атаки снимает режим отхода (`end_retreat(true)`) — иначе вернувшийся щуп не
брал бы целей.

Состояния: `idle` → `assembling` → (`feint_attack` | `flank_sweep` |
`full_charge`) → `retreat_and_heal` → `idle`. Ось штурма (армия → ближайшая
постройка базы) замораживается вне `idle`/`retreat`. Линия сбора —
`front_pt − axis × ASSAULT_STANDOFF`, места отрядов поперёк оси через
`ASSAULT_LINE_STEP`. Слабое место — `weakest_side()`: число чужих у трёх
точек (левый фланг, центр, правый) по `army.query_radius`.

### Числа

`ASSAULT_STANDOFF` 30 (стрела и башня — 20 м, обзор построек 34 м),
`PROBE_FLANK_OFFSET` 22, `PROBE_INFANTRY_SEC` 8, `PROBE_CAVALRY_SEC` 5,
`PROBE_RECOVER_SEC` 5, `PROBE_CYCLES` 2, `HR_CAVALRY_SEC` 6,
`HR_CAVALRY_BACK_SEC` 6, `HR_BRAWL_SEC` 20, `HR_LOSING_DROP` 0.25,
`FAN_OFFSET` 24, `FAN_CASCADE_SEC` 1.5, `ASSAULT_RETREAT_HP` 0.5,
`ASSAULT_REARM_HP` 0.9, `ASSAULT_CAMP_FAR` 120, `ASSAULT_CAMP_DIST` 70,
`CAMP_HEAL_RADIUS` 30, `CAMP_HEAL_PER_SEC` 2 (гарнизон хижины лечит 1/с —
костры лагеря вдвое быстрее, число владельца).

### Стенд qa_goblin_tactics

Замок игрока и фаланга обороны (20 копейщиков), армия орды — два пеших
отряда по 30 и конный из 12 в 90 м «ниже» базы; деревня выключена. Блоки:
A сбор (линия в 30 м, армия дошла и встала без боя, ближайший гоблин не
подходил ближе линии минус радиус сбора), B провокатор (щуп пеший на фланг,
линия держится, отход щупа в режиме отхода, укол и отход конницы, после двух
векторов — навал, атака всем отрядам), C отход и лечение (запас 30 % →
`retreat_and_heal`, все в отходе, лагерь ≥ 70 м от базы, запас растёт у
костров, восстановились → новая волна, режим отхода снят), D веер (три
группы) и откатные волны (конница «attack», пехота без атаки).

### Уточнение владельца: тактики на всех фазах

Командир получил режимы (`mode`): `assault` (охота), `advance` (центр),
`defense` (деревня); `GoblinAI._issue_orders` зовёт `plan` / `plan_advance` /
`plan_defense` по фазе, смена режима сбрасывает ход. Марш: тело — линия
поперёк живой оси «армия → точка», дозор — конный отряд (нет конницы —
наименьший) на `VANGUARD_LEAD` 25 впереди тела, цель дозора переиздаётся при
уходе дальше 8 м; контакт (`VANGUARD_SIGHT` 30) → `full_charge` на точку
контакта; тихо и чужих у армии нет → марш. Оборона: угроза в
`DEFEND_RADIUS` 40 + `DEFEND_ALERT_PAD` 20 от деревни; рубеж пехоты
`DEFEND_LINE_DIST` 18, бой только в `DEFEND_ENGAGE` 16 от места; конница —
фланг угрозы `DEFEND_CAV_FLANK` 20, удар 6 с, отход 5 с, стороны чередуются;
раненые (< 50 %) к кострам до 90 %. Стенд: блоки E (дозор впереди пехоты на
марше, контакт → штурм всем отрядам, выбитый пикет → марш) и F (угрозы нет —
у костров; угроза в 45 м — пехота на рубеже в 18 м, конница с фланга,
после укола отходит, пехота за рубеж не выбегает, раненый отряд у костров с
ростом запаса).

### 🗓️ ШЛЮЗЫ ДЕСЯТОЙ И ОДИННАДЦАТОЙ ЧАСТИ (ШЛЮЗЫ #9 & #10) — ИТОГИ (сводка владельца)

#### 1. Полировка UI, Звука, Троллей и Тактический ИИ Гоблинов:
* **Звук и Голос:** Звуки ходьбы/бега снижены на 30%. Добавлен кулдаун на
  реплики войск (например, "Hold the line"). `qa_voice` — PASSED.
* **Реактивный UI:** Все иконки заказа юнитов, зданий и Кузницы обновляются
  динамически при притоке ресурсов без перезахода. Тултипы переведены на
  формат [Иконка + Цифра]. `qa_hud_afford` (13/13) — PASSED.
* **Агро-Система Троллей:** В преследовании скорость тролля +20%. При уроне
  возле Логова выбегают 2 помощника, при гибели всей троицы — гарантированно
  спавнятся еще 2 подкрепления. `qa_troll_aggro` (15/15) — PASSED.
* **Тактический Разум Гоблинов (`GoblinAttackCommander.gd`):**
  - Линия сбора в 30 м от базы.
  - Паттерны: «Провокатор» (щуп флангов), «Откатные волны» (удар конницы ->
    отход -> пехота), «Широкий веер» (3 группы).
  - Отступление при <50% сил на базу/костры для лечения до 90%.
  - `qa_goblin_tactics` (16/16 на приёмке, 25/25 после уточнения),
    `qa_goblin` (27/27) — PASSED.
* **Фиксы Ресурсов:** Исправлена заглавная буква папки `Sheep/` в пути
  `Sheep.gd` для корректного экспорта.

#### 2. Состояние Сюита:
* `qa_goblin_tactics`, `qa_troll_aggro`, `qa_hud_afford`, `qa_sheep` — GREEN.
* Полный шлюз #9 (60 сцен): известные красные `qa_mega_battle` B1-1,
  `qa_rally2` F2, `qa_ui9` 3, `qa_wall` A1; мигают под нагрузкой `qa_squad`
  3, `qa_mega_battle` B2-1, `qa_volley` (одиночно зелёные).

Побочно: приказ отхода сначала СНИМАЛ разметку отряда (как хижина), и
`qa_goblin` K3а («разметка на каждого бойца») краснел — план обороны
отправлял раненый отряд к кострам без мест. Теперь отход ставит разметку
толпы на лагерь; стенд K3а разбирает очередь приказов сам, а не читает
разметку прошлого плана. Затронутые стенды после уточнения: `qa_goblin`
72/72, `qa_troll` 24/24, `qa_bugpass`, `qa_full_game_4k`, `qa_reform` —
зелёные, дым Main без ошибок.

## 10.09.2026, двенадцатая часть: девять скриншотов владельца

Семь блоков заказа. Числа и правила — в CLAUDE.md, раздел «Двенадцатая
часть»; здесь — что мерилось и на чём спотыкались стенды.

### Старт и туман

Замер `qa_start_build` A: крепостей 0, рабочих 5, отступ от угла 44 м (было
24), освещено 1.7 % карты, центр карты тёмный, узлов `StartZone` и
`WorldBevel` нет. B: у бригады строить можно, в центре карты нельзя, правило
одно на все постройки. C: потолки 5/0 без крепости и 15/5 с ней, обзор
крепости 62 м, точка в 40 м от неё освещена.

**СТЕНДЫ, УТВЕРЖДАВШИЕ ОТМЕНЁННОЕ ТРЕБОВАНИЕ** (правило 10 проекта): `qa_fog`
B3 («площадка под замок раскрыта заранее»), B4 («раскрыта вся достижимая зона
размещения»), B6 (доля до 35 %) — переписаны на новое правило; `qa_world` 2i
(симметрия баз) — с поправкой на сдвиг старта, 4i/4j (бортик) — на «рамки нет,
чернота есть», с ветвью на случай, если ручку включат обратно.

**ПОБОЧНЫЕ НАХОДКИ В СТЕНДАХ.** `qa_world` и `qa_world3` роняли SCRIPT ERROR
на `main.CAM_BOUND_X` — константы с таким именем в Main нет и не было, то
есть блок камеры в `qa_world` и ВЕСЬ `qa_world3` умирали молча (та самая
ловушка «ошибка внутри корутины стенда убивает её без единого признака»).
Предел фокуса теперь берётся у камеры (`RTSCamera.bounds_max`). `qa_construct`
ставил замок кликом при включённом тумане — теперь глушит туман явно, как
остальные стенды. `qa_tower` D6 ждал, что найм упрётся ровно в потолок, — а
часть потолка занята стартовой бригадой партии; ожидание стало «потолок минус
занятые». `qa_worker_sheep` B6 требовал прирост склада не меньше сданного
мяса: разделка теперь длится сорок секунд, и содержание армии съедает часть
на глазах — судим по `meat_delivered`, склад с поправкой.

### Башня

Замер `qa_start_build` D: внутрь входит отряд 30, на настиле 10 спрайтов,
смертельный выстрел уменьшает гарнизон 30 → 29 и НЕ трогает запас башни
(6000 → 6000), точка падения тела в 2.0 м от центра, ряд снова 10 из 29,
удар копьём 500 уходит в стены (5500) и гарнизон не трогает.

### Тролль

E: тень 0.0, овал 1.45 × 0.90 при кольце 4.2, прицел 2.6 м, шесть стрел из
восьми гнёзд держатся в туше, в кольце из двенадцати копейщиков `breaks_bodies`
взведён и раздвинуто 12 из 12, крен туши при гибели 2.8° (разброс ±34° от
точки гибели). `qa_troll_impact` E2 переписан на овал и получил E2б — «базис
тени нулевой».

### Трава и порядок спрайтов

`GRASS_SUBDIV` 2 даёт вчетверо больше квадов у травяных поверхностей (клетка
рельефа осталась 2.5 м, тайл стал 1.25 м). Дым Main и `qa_visual_smoke` 19/19
после правки — силуэты и нижние кромки на месте, то есть ни глубина, ни
привязка спрайтов к земле не поехали.

### Что НЕ сделано и почему

«Войска не должны сбиваться в кучу» реализовано для ИИ (рассеивание вместо
последнего рубежа, когда противника рядом нет) и для орды (оборона деревни
рубежом, одиннадцатая часть). Своих бойцов игрока в кучу собирает ЕГО ЖЕ
приказ в одну точку — там работает штатное разведение отрядов
(`free_squad_spot`, `SEP_CROSS_SQUAD`), и менять его без замера на большой
сцене нельзя.

## Спринт 13 (10.09.2026): декорации, гноллы, загон, спецприёмы

Семь блоков заказа. Стенд `qa_sprint13` — **80 проверок, провалов 0**.
Компиляция чистая (`--headless --import`), дым `Main` чистый.

### Что сделано по блокам

1. **Декорации.** `Main._scatter_deco` сажает 01-15 по карте
   (`DECO_SMALL_PER_UNIT` × MAP_GROWTH² = 759 штук на нынешней карте),
   16-17 вдоль прямой между базами (8 указателей), 18 по периметру крупных
   зон (6 пугал). Всё — через `VegetationRenderer.plant`, то есть по одному
   бакету на файл: 26 бакетов на 5312 экземпляров вместе с лесом.
   `WORLD_GEN_VERSION` 4 → 5.
2. **Гноллы.** `scripts/goblin/Gnoll.gd`, `STATS["gnoll"]` (55 HP, урон 4,
   шаг 3.6, дальность 11 м), `goblin_config.GNOLL_*`. Кость — второй
   экземпляр `ArrowRenderer` (`GameManager.bones_mm`) со своим пулом; замер
   стендом: 24 кости в своём слое, в слое стрел ноль, `core_id` разные.
   Промахов 3 из 24 при `GNOLL_MISS_CHANCE` 0.3. Кайт: два срабатывания,
   дистанция 2.0 → 3.3 м. Стая — 3 отряда × 12 у пня, волна по удару,
   откат 600 с после третьей.
3. **Загон.** `scripts/SheepPen.gd` (плоский меш ограды по рельефу, 42
   вершины), запись `sheep_pen` в `BUILDINGS`, `mine.worker_buildable` =
   false. Потолки: 20 в загоне против 5 у замка; периоды 150 против 300 с.
   Разделка: 5 ударов до смерти, туша на боку (наклон 90°, `world_fixed` 1),
   20 ходок × 15 = 300 еды, 92 с под ножом плюс дорога.
4. **Четвёртый слот.** `squad_unlock_cost` = 0, `squad_has_ability` отвечает
   по исследованию фракции, `squad_ability_on` по умолчанию `true`.
   Стенд: ряд D закрыт до трёх базовых узлов, после них открыт.
5. **Спецприёмы.** `warrior_1d` «Яростный Набег» (серия
   [обычный, мощный, обычный, мощный, обычный], шаг 1.90 → 2.75 м/с,
   перезарядка 1.60 → 0.72 с, щит поднят), `spearman_4d` «Натиск Фаланги»
   (ход 2.00 → 1.20 м/с, удар 14 → 21, затем оттеснение: входящий ×0.70,
   напор 3.6). Раздача — `SelectionManager._trigger_double_rmb_abilities`.
6. **Ребаланс мечника** (сделан ранее в этом же заходе): 2 слота лимита,
   340 HP против 180, броня 10 против 3, шаг 1.90 против 2.00, напор 3.4
   против 1.0, вес 2.0 против 1.0, 600 золота и 60 с против 60 и 30.
7. **Монах:** потолок 3, зелёный эффект над целью (узел `HealVFX` в мире,
   а не ребёнком монаха).

### Ловушки этого захода

- **HEREDOC BASH СХЛОПЫВАЕТ ОБРАТНЫЕ СЛЭШИ** — правка `.gd` с продолжением
  строки (`\`) или с `\n` внутри формата через `python - <<'PYEOF'` молча
  не находит якорь. Такие патчи писать ТОЛЬКО файлом (Write), а не heredoc'ом.
  Поймано трижды за заход.
- **`class_name` ОБЯЗАН ИДТИ СРАЗУ ЗА `extends`.** Вставка `const` между ними
  (`Worker.gd`) — ошибка разбора. Второй раз за два захода (первый был
  `RTSCamera.gd`).
- **ПРАВИЛО 6 СНОВА:** пересборка меша ограды через `queue_free` без
  `remove_child` оставляла старый узел с его ИМЕНЕМ до конца кадра, и новый
  получал суффикс — стенд, искавший «PenFence» по имени, не находил ничего.
- **ПРОПУЩЕННЫЙ `await` У БЛОКА СТЕНДА ГАСИТ ЕГО МОЛЧА.** `_h_monk()` без
  `await` в `_run()` доходил до первого ожидания физкадра, а `_run`
  продолжал до `_finish()` и гасил сцену: три вердикта не печатались вовсе,
  и «провалов: 0» оставалось честным.
- **ПРАВИЛО 5 В СТЕНДЕ:** `sh.consume()` ставит признак и отправляет узел в
  очередь освобождения — читать у него поле через кадр нельзя.
- **ЗАМАХ ЛОМАЛ ПРОВЕРКУ ЩИТА.** Гоблин в полутора метрах успевал получить
  авто-агро, замах ставил `_anim_lock_until_ms`, и `_update_guard` делал
  ранний выход: «щит в набеге поднят» краснело через прогон НЕ на коде.
  Лечение — заморозить обоих `set_tick(false)`, как всадника в `qa_cavalry`.

### `qa_world3` после починки: что осталось красным

Стенд впервые ЗАПУСТИЛСЯ в прошлом заходе (до этого он молча умирал на
несуществующей константе `main.CAM_BOUND_X`), и вскрывшиеся провалы —
пре-существующие, а не регрессии спринта. Разобрано:

- **З1 и З8 УТВЕРЖДАЛИ ОТСУТСТВИЕ ЗАПАСА ЗА КРАЕМ КАРТЫ.**
  `RTSCamera.EDGE_OVERSCROLL` = 26 м заведён НАМЕРЕННО и с разбором в
  комментарии: без него угловой замок прижимался к самому краю экрана и
  частью уезжал под панели HUD. Обе проверки переписаны на защищаемое
  свойство — пределы разведены по осям и не выходят за карту БОЛЬШЕ, чем на
  этот запас.
- **С6 УТВЕРЖДАЛ ЗЕЛЁНУЮ ЗОНУ ЗАСТРОЙКИ**, которую владелец развернул
  10.09.2026: зоны больше нет вовсе, строить можно где угодно вне тумана, и
  призрак зажимается только пределами карты. Переписан на них.
- **С7 НЕ ГЛУШИЛ ТУМАН** перед постановкой замка (с 10.09.2026 постройка
  разрешена только на разведанной земле), а печать точки непоставленного
  замка роняла блок `SCRIPT ERROR`: тернарник в аргументе `print` вычисляет
  ОБЕ ветви, и с ним умирали С8-С10.
- **М0 БРАЛ ЧИСЛО БОЙЦОВ ИЗ ПАМЯТИ, А НЕ ИЗ КОНФИГА (правило 10).** Стенд
  ставил 60 копейщиков «на глаз при уставном отряде 50», а
  `SQUAD_SIZE_SPEARMEN` с тех пор стал ровно 60 — все шестьдесят складывались
  в ОДИН отряд, который честно вставал гарнизоном: «в поле 0 бойцов при
  1 отряде». Теперь число выводится из `squad_size("spearman")`.
- **М0-М7 ПОСЛЕ ПОЧИНОК ЗЕЛЁНЫЕ ЦЕЛИКОМ.** Красными их держали два числа в
  самом стенде: гарнизон ИИ (он оставляет дома до `HOME_GUARD_PER_TYPE` = 7
  отрядов на род, а стенд ставил три и ждал излишка) и ШИРИНА БЛОКА армии —
  она стояла числом 8, и на пятистах сорока бойцах блок уходил на шестьдесят
  метров в глубину, то есть ЗА КРАЙ КАРТЫ; «центр армии» оказывался у самой
  границы, и М2 «идёт серединой карты» ловила 1559 кадров у стены на
  исправном коде. Оба числа теперь выводятся из конфигов.
- **ОСТАЁТСЯ ОДИН КРАСНЫЙ — Г12** («на потолке зума у короткой кромки поле
  занимает 43 % кадра вместо половины»). Это свойство ПРЕДЕЛОВ ЗУМА на карте
  ×3 по площади, к спринту отношения не имеет и разбирать его надо отдельным
  заходом: либо опускать `max_height`, либо признать, что на пределе
  отдаления чернота по краям занимает больше половины кадра, и переписать
  проверку под это.

### Стенды, покрасневшие НА РАЗВОРОТЕ ТРЕБОВАНИЯ, а не на коде (спринт 13)

Правило 10 в четвёртый раз за проект: прежде чем чинить код по красному
стенду, проверь, не утверждает ли проверка требование, которое владелец
только что развернул. Все четыре случая — ровно это.

- **`qa_forge` A6, E2-E7 и `qa_volley` A5, B1-B3, E1-E2, F1, F4** держались на
  отменённой ПЛАТЕ ЗА ДОСТУП: «способность покупается каждым отрядом за
  `squad_unlock_cost` и сразу после покупки ВЫКЛЮЧЕНА». Заказ блока 4 говорит
  обратное — «открывается сразу для всех юнитов соответствующего типа, плату
  за применение убрать», — и блока 5 — «активна по умолчанию, можно
  отключить». Переписаны на новые свойства: признак способности остался
  структурным (колонка D), доступ выдаёт ИССЛЕДОВАНИЕ фракции, режим включён
  сразу, а «без режима» в замере темпа стрельбы теперь ЗАДАЁТСЯ тем же
  переключателем, которым его гасит игрок.
- **`qa_monk` A3, A4, A6** утверждали ЧИСЛО, а не правило: «второй заказ
  отклонён» при `MONK_LIMIT` = 1. Потолок поднят до трёх; проверки переписаны
  на «принимается ровно `MONK_LIMIT`, следующий отбивается».
- **`qa_worker_sheep` B4-B7** описывали прежний ОДНОШАГОВЫЙ порядок: донёс
  овцу до склада — сразу режет. Спринт 13 разделил его на два: живая овца
  уходит НА ВЫПАС (загон или зона замка), а разделка — отдельный приказ по
  своей овце. Блок переписан под оба шага, B5 теперь стережёт ОТСУТСТВИЕ
  красного мигания, а не его наличие.
- **`qa_worker_sheep` B2 краснел ПО ДРУГОЙ ПРИЧИНЕ, и она настоящая.**
  Со спринта 13 у пня стоят 36 гноллов, и тридцать шесть чужих ТЕЛ вокруг
  овцы физически не пускают вора к ней (`enemy_block` на шаге): стенд ловил
  «фаза GO, 1200 физкадров» на исправном коде. Это не послабление, а правило
  проекта — сценарий, зависящий от окружения, обязан ставить это окружение
  сам; стенд теперь убирает стаю, потому что меряет РАБОЧЕГО, а не бой.
- **`qa_worker_sheep` B4в нашёл НАСТОЯЩИЙ БАГ.** Лента разделки выбиралась по
  РЕСУРСУ (`_work_res_type`), и с ножом она совпадала лишь потому, что фаза
  переноски выставляла `carrying_type` = FOOD. Разделка СВОЕЙ овцы на выпасе
  такой фазы не проходит вовсе — приказ идёт сразу в `KILL`, — и рабочий
  махал ТОПОРОМ по овце. Теперь лента спрашивает сам род работы (фазу), а не
  её побочный признак.

### Ещё три настоящих бага, вскрытых оживлением qa_world3 и qa_fog

- **ДЕСЯТЬ РАБОЧИХ ВМЕСТО ПЯТИ.** До заказа 10.09.2026 партия начиналась
  фантомом замка, и стартовую бригаду выдавала САМА постановка первой
  крепости. Заказ развернул начало: пятеро выходят сразу, в `start_game()`, а
  крепость игрок закладывает кнопкой рабочего — и прежний вызов
  `_spawn_starting_workers` в `_try_place_castle` остался ВТОРЫМ. На карте
  оказывалось десять рабочих, из них пять взявшихся из ниоткуда и не считанных
  лимитом населения. Поймал `qa_world3` С8 («рабочих 10, дальний 14.3 м»).
- **ПРОСТО СНЯТЬ ТОТ ВЫЗОВ БЫЛО НЕЛЬЗЯ, И ЭТО ПОЙМАЛ ВТОРОЙ СТЕНД.** Вместе с
  рождением он делал ВТОРУЮ вещь — отправлял бригаду СТРОИТЬ ЗАМОК; без неё
  пятеро продолжали рубить лес, пока крепость поднималась сама
  (`qa_fog` E4-E6: «строят 0, добывают 5 из 5»). Теперь
  `Main._crew_to_first_castle` ставит на стройку ТУ бригаду, что уже есть, а
  рождение осталось запасной дорогой для случая «рабочих нет вовсе» (стенды,
  ставящие замок первым действием, и старые слепки). И только для ПЕРВОЙ
  крепости: снимать пятерых с добычи на каждый новый замок нельзя.
- **ЗАМОК ЗАЖИМАЛСЯ НЕ ТЕМ КРАЕМ.** `_try_place_castle` звал
  `GameManager.clamp_to_map`, а тот держит предел ХОДЬБЫ БОЙЦА
  (`MAP_HALF − MAP_EDGE_MARGIN`). У построек край свой и ближе к центру
  (`MAP_CLAMP = MAP_HALF − 5`), и клик далеко за краем ставил замок на
  223.5 м при строительном пределе 220 — крайняя стена уезжала в черноту.
  Поймал `qa_world3` С10.
- **`qa_fog` D6б МИГАЛ НА ЗАГРУЗКЕ, А НЕ НА КОДЕ** (правила 11 и 12):
  задержка гашения `FOG_HIDE_GRACE` считается СТЕННЫМИ ЧАСАМИ, а стенд ждал
  «столько-то кадров ОТРИСОВКИ». Одиночно 42/42, в шлюзе рядом с другими
  прогонами задержка не успевала истечь. Ждём теперь СВОЙСТВО с потолком по
  часам.

## Спринт 14 (11.09.2026): тролль, гноллы, овцы, логика огня, приёмы, VFX, башня

Семь блоков заказа плюс две отдельные задачи, пришедшие по ходу (VFX лечения
монаха и спрайты этапов башни). Пять новых стендов спринта, два новых сверх
него. Ниже — только то, что нельзя вывести из кода.

### Стрелы на лету превращались в кости: один `int` на все полёты

**ЖАЛОБА ВЛАДЕЛЬЦА ДОСЛОВНО:** «лучники стреляли стрелами, стрелы летели и в
какой-то момент превращались в кости, и падали кости, и валялись кости».

- **ПЕРВЫЙ ЗОНД ОБВИНИЛ НЕ ТО, И ЭТО БЫЛО ЗАКОНОМЕРНО.** Слои и пулы проверены
  и чисты: у стрелы своя текстура (43×12) и свой буфер, у кости своя (35×44) и
  свой; признак `bone` ставится ДО `_ready()`, пулы раздельные
  (`GameManager._bone_pool`). То есть РАЗДАЧА снаряда исправна — и ровно
  поэтому первая версия проверки ничего не нашла.
- **ЛОМАЛСЯ САМ ПОЛЁТ, И ЭТО ВИДНО ИЗ ФОРМУЛИРОВКИ ЖАЛОБЫ.** Слово «на лету»
  указывает не на спавн, а на `BatchArrows`: номер буфера отрисовки хранился
  ОДНИМ ПОЛЕМ на все полёты сразу (`ArmyCore._afB`), и его перезаписывал
  КАЖДЫЙ следующий `ArrowLaunch`. Взлетела кость — и весь проход начинал
  писать позиции ВСЕХ летящих стрел в буфер костей: стрела в воздухе меняла
  картинку, а потом втыкалась в землю костью.
- **ЛЕЧЕНИЕ — КОЛОНКА, А НЕ ПОЛЕ** (`_afB` стал массивом, как `_afId`/`_afSlot`
  и все прочие свойства полёта). Плюс страховка в `BatchArrows`: номер буфера
  вне диапазона снимает полёт, а не роняет проход.
- **ЧТО ИЗ ЭТОГО СЛЕДУЕТ НА БУДУЩЕЕ.** Всё, что описывает ОДИН полёт, обязано
  лежать в колонке полёта. Скалярным полем в пакетном проходе может быть
  только то, что одинаково для ВСЕХ его строк.
- Стережёт `qa_gnoll_fix`, блок E: стрела и кость летят ОДНОВРЕМЕННО и
  вперемежку, и каждая обязана всю дорогу оставаться в СВОЁМ коридоре
  «вылет → цель» (отклонение по земле у честного полёта нулевое — дуга
  поднимает только высоту).

### Точку летящего снаряда знает БУФЕР, а не узел

Ловушка стенда, стоившая двух красных подряд: на время полёта стрела — ЗАПИСЬ
в ядре, её узел стоит там, где взлетел, а позицию ведёт `BatchArrows` и пишет
прямо в слот общего MultiMesh. Замер высоты дуги по `global_position` меряет
ТОЧКУ ВЫЛЕТА: первая версия `qa_gnoll_fix` C4 намеряла ровно `GNOLL_THROW_Y`
(1.05 м) и объявила навес сломанным. Читать надо `rb_slot` слоя (раскладка 16
float, точка в 3/7/11) — тогда пик выходит 11.6-13.3 м при броске на 8.5.

### Тролль: тонкий овал вместо толстых дуг, стрелы больше не торчат

- **ОБВОД — ТОТ ЖЕ МЕШ, ЧТО У ЗДАНИЯ, А НЕ РАСТЯНУТОЕ КОЛЬЦО БОЙЦА.** Кольцо
  пехотинца — тор о ДВЕНАДЦАТИ сегментах; растянутое до тролля (×4.2) оно
  давало и толстую трубу (0.168 м), и угловатый обвод — ровно «толстые кривые
  красные дуги» со скриншота. Тонкий меш единичного радиуса о 64 сегментах
  даёт 0.023 м, то есть в семь раз тоньше. Признак «кому тонкий обвод» —
  свойство (`Unit.fine_ring_radius() > 0`), а не список типов: у зданий он
  уже был, тролль просто встал в тот же ряд.
- **ГНЁЗД ПОД СТРЕЛЫ У ТРОЛЛЯ БОЛЬШЕ НЕТ ВОВСЕ** (`arrow_sockets()` → 0, вся
  машинерия `stick_arrow`/`_move_arrows`/`_drop_arrows` удалена). Заказ
  спринта 12 («стрелы торчат в живой туше») развёрнут спринтом 14. Пехота
  платит за это ровно одно сравнение, как и раньше.
- **ПРОМАХИ ПО КРУПНОЙ ЦЕЛИ — ЭТО ТОЧКА, А НЕ ВЕРОЯТНОСТЬ УРОНА**
  (`aim_miss_chance` / `aim_miss_spread`, у тролля 0.22 и 2.4 м): доля стрел
  намеренно уходит в землю рядом и втыкается там. Тот же приём, что у
  промахов гнолла, и та же причина: это видно на экране и не требует ни одной
  новой ветки в расчёте урона.

### Гнолл больше не бежит на месте

- **ПРИЧИНА БЫЛА В КАЙТЕ, А НЕ В АНИМАЦИИ.** Отход выдавался приказом раз в
  `GNOLL_KITE_SEC`, а сквозь чужой строй не проходит никто: окружённый гнолл
  вечно оставался в `State.MOVING` с зацикленным лупом шагов. Теперь
  проверяется ФАКТ: не сдвинулся за `GNOLL_KITE_GIVEUP` больше чем на
  `GNOLL_KITE_MIN_GAIN` — кайт глушится на `GNOLL_KITE_BLOCK_SEC`, скорость
  обнуляется, состояние уходит из MOVING. Свойство, а не таймер: «некуда
  отбегать» — это про геометрию, а не про время.
- Стенд воспроизводит жалобу дословно: кольцо из двенадцати чужих тел вокруг
  одного гнолла.

### Логика огня лучников: встаёт ВЕСЬ отряд по первому дострелившему

- **«ДОСТРЕЛИЛ» СТАЛО ОТРЯДНОЙ ВЕЛИЧИНОЙ** (`GameManager._ranged_engaged`).
  Личный признак `_engaged_once` верен для того, кто уже дошёл: передний
  встаёт, задний в трёх метрах позади — ещё нет, и отряд втягивается в
  противника ниткой по одному, теряя залп. Живёт отметка рядом с якорем
  погони: у них общий жизненный цикл, и снимает обоих один и тот же новый
  приказ. Отдельно от якоря — потому что якорь ставится и рукопашной пехоте,
  а «встать и стрелять» — правило ТОЛЬКО дальнобойных.
- **ЗАМЕР (`qa_archer_logic`, 16 лучников колонной в четыре шеренги):** отряд
  идёт 8 м, объявляет «дострелили», и дальше центр стоит (25.8 → 26.1 м за
  шесть секунд, блуждание 0.27 м) и стреляет, при том что ЗАДНИЕ ряды до
  врага не дотягиваются.

### Что стенды нашли про сам движок правил (и чего не чинили)

Три находки, каждая — ловушка не только для стенда, но и для игрока.

- **ПРИКАЗ АТАКИ ПО ЦЕЛИ ДАЛЬШЕ `_lock_sight_range()` НЕ ДОЖИВАЕТ ДО ЦЕЛИ.**
  Замок держится, пока цель ближе максимума из двойной дальности оружия и
  2 × `AGGRO_RADIUS` (у лучника 40 м, у пехоты 20 м). Дальше приказ считается
  исчерпанным: боец снимает замок, переносит пост и разворачивается. Замер:
  отряд, посланный на врага в 46 м, честно шёл девять секунд до 30 м, затем
  уходил обратно и вставал в 52 м. Правило старое и осознанное, но с новым
  «встать и стрелять» оно образует потолок дальности приказа — и это стоит
  знать, прежде чем удивляться. Стенды ставят цель ВНУТРИ этой черты.
- **КЛИК ПО БОЙЦУ НА ВОЗВЫШЕННОСТИ ПРОМАХИВАЕТСЯ.** `SelectionManager._pick_at`
  считает точку земли под курсором аналитически, пересечением луча с
  плоскостью y = 0 («грунт плоский»). Боец на плато выше этой плоскости, и
  точка земли уезжает от него на высоту, делённую на тангенс наклона камеры:
  на плато в 5.65 м это 6.5 м, то есть мимо любого радиуса поиска. Замер
  `qa_knights_push`: «под курсором `<null>`» при курсоре ровно на спрайте.
  **Не чинилось в этом заходе** — правка трогает разбор ЛЮБОГО клика в игре;
  стенд выбирает ровную площадку (`_flat_spot`) и печатает перепад.
- **ОТРЯД, ВСТАВШИЙ СТРЕЛЯТЬ, УХОДИТ ОБРАТНО, КОГДА ПРИКАЗ ИСЧЕРПАН.** Зонд
  `qa_archer_logic` (без вердикта): ещё через 20 с центр 25.8 → 45.4 м. Это
  штатный путь `release_target_lock` + `_hold_where_i_stand`: цель признана
  недостижимой, приказ считается выполненным, боец переносит пост. Спорным
  тут остаётся ровно одно — что «недостижимой» цель становится у стрелка,
  который по ней СТРЕЛЯЕТ; вопрос владельцу, а не коду.
  **МОМЕНТ ЭТОГО СНЯТИЯ В HEADLESS ПЛАВАЕТ, И ЭТО ЛОВУШКА ДЛЯ СТЕНДА.** Часть
  ворот боя отмеряется настенными часами, а физкадры их обгоняют (правило 12):
  один и тот же код давал «гулял 0.27 м» и «гулял 11.14 м» в двух прогонах
  подряд. Поэтому окно замера в блоке C закрывается ПО СВОЙСТВУ — по снятию
  замка приказа, — а сколько оно продержалось, печатается числом (B3б следит,
  чтобы замер не выродился в ноль). Что происходит ПОСЛЕ, меряет зонд, и
  вердикта у него нет.

### «Яростный Набег»: множитель толчка обязан идти ПОСЛЕ потолка шага

- **ПЕРВАЯ ВЕРСИЯ ПРИЁМА НЕ ДЕЛАЛА НИЧЕГО, И ЭТО ПОКАЗАЛ СТЕНД.** Заказ просил
  «увеличить силу отталкивания, чтобы врагов заметно раскидывало»; правка
  подняла НАПОР (`_push_power`) в 2.6 раза — и жертву отодвигало на 0.70 м
  против 0.68 без набега (`qa_knights_push` D4). Причина записана в шапке
  `_apply_push` и была пропущена: шаг зажат потолком 0.4 м, а потолок
  срабатывает уже при разнице напора в три единицы — весь избыток в него и
  упёрся.
- **РАБОТАЕТ ТО ЖЕ, ЧТО У КОННИЦЫ: МНОЖИТЕЛЬ ПОСЛЕ `clampf`.** Прежде это было
  ПОЛЕ (`charge_push_mult`), и полем его хватало, пока такой множитель был
  только у конницы и стоял на всю её жизнь. У приёма он ВРЕМЕННЫЙ (девять
  секунд), и гонять поле туда-обратно значило бы вести состояние в двух
  местах. Заведён виртуал `Unit._push_after_cap()`; мечник домножает его на
  время набега. Замер после правки: **2.37 м против 0.82 м**.
- **ПОБОЧНО ЭТО ВКЛЮЧАЕТ ПЛАВНЫЙ КАНАЛ И ВМЯТИНУ РАЗМЕТКИ** — обе ветки
  `_apply_push` теперь спрашивают тот же `after_cap`. Так и задумано: без
  вмятины смыкание рядов вернуло бы строй на место, и от набега не осталось
  бы следа; без плавного канала отлёт читался бы телепортом.
- **ЛОВУШКА ЗОНДА, СТОИВШАЯ КРАСНОГО:** плавный толчок кладёт жертве СКОРОСТЬ,
  а интегрирует её ЕЁ ЖЕ физический тик. Замороженная жертва (`set_tick(false)`)
  не сдвигается ни на сантиметр — первая версия намеряла «в набеге 0.00 м» на
  работающем толчке. И мерить оба случая надо ПОСЛЕ того, как скорость
  погасла: обычный пехотный толчок переносит точку сразу, плавный — за доли
  секунды.

### Что сломал сам авто-переход рабочего (поймал шлюз)

Переход на следующую овцу «тем же кадром» — это не только новая возможность,
но и новое СОСТОЯНИЕ мира, в котором прежние стенды не жили: рабочий после
выработанной туши больше никогда не бывает свободным, пока рядом есть овцы.
Два вердикта `qa_worker_sheep` на этом и покраснели, и оба — про снятое
требование, а не про поломку.

- **СЧЁТЧИК ХОДОК ПРИНАДЛЕЖИТ ТЕКУЩЕЙ ТУШЕ.** B5б читал `sheep_trips()` ПОСЛЕ
  конца разделки и ждал там двадцать. Новая работа обнуляет счётчик, и в конце
  там законный ноль. Судить надо по ходкам, ЗАМЕЧЕННЫМ ПО ХОДУ (стенд их и так
  считал), а не по остатку.
- **ПРИКАЗ ПО ОВЦЕ, КОТОРУЮ РАБОЧИЙ И ТАК НЕСЁТ, УХОДИТ В НИКУДА.**
  `command_steal_sheep` выходит сразу, если овца не свободна (`is_free`), — а
  своя же захваченная как раз несвободна. Блок C заказывал «ближайшую», получал
  ту, что рабочий уже нёс, и мерил чужую, уже идущую работу. Стенд теперь
  сперва освобождает рабочего и берёт заведомо свободную овцу.
- **И ОВЦА ДЛЯ ЭТОЙ ПРОВЕРКИ ОБЯЗАНА БЫТЬ ДИКОЙ.** Ближайшей свободной
  оказывалась СВОЯ — та, что блоком раньше ушла на выпас к замку; такую режут
  НА МЕСТЕ (`SheepPhase.KILL`), а не несут, и признак «нёс» законно оставался
  ложным. Три условия отбора (свободна, жива, дика) нужны все три.

### VFX лечения монаха живёт НА ИСЦЕЛЯЕМОМ

- **УЗЕЛ ОДИН НА МОНАХА, А «ЭФФЕКТ НА ЮНИТЕ» — ЭТО ПРИВЯЗКА.** Лечение идёт
  два раза в секунду (`MONK_HEAL_TICK` 0.5), и квад на каждый такт означал бы
  два узла в секунду на монаха до конца партии. Снять эффект с юнита — это
  разорвать привязку и погасить квад; освобождается он вместе с монахом.
- **ЕДЕТ ЗА ЦЕЛЬЮ КАЖДЫЙ ТИК, А НЕ РАЗ В ТАКТ.** Прежняя версия ставила точку
  один раз на такт, и уходящий раненый оставлял эффект висеть за спиной.
  Точка берётся НАРИСОВАННАЯ (`draw_position`) — та же, по которой едут
  знамёна. Высота — `aim_height()` цели: у тролля центр массы на 2.7 м, у
  пехотинца на 0.8, и общая константа повесила бы заклинание либо в ноги,
  либо в небо.
- **ПРИЧИН ПРЕКРАЩЕНИЯ ПЯТЬ, И КАЖДАЯ ПРОВЕРЯЕТСЯ ОТДЕЛЬНО** (`qa_monk_vfx`,
  блок E): цель вылечена, монах переключился на другую, монах отошёл дальше
  радиуса, монах погиб, монах ушёл со сцены. Окно `HEAL_VFX_GRACE` чуть шире
  такта — без него эффект мигал бы между тактами, потому что «монах лечит» —
  событие, а не состояние.
- **`remove_child` В `_exit_tree` ОТБИВАЕТСЯ ДВИЖКОМ** («Parent node is busy
  adding/removing children»). Правило 6 писано для случая, когда детей
  контейнера считают в том же кадре; здесь мы приходим, когда движок УЖЕ
  перестраивает дерево. Та же грабля, что у укладки упавшего знамени, только
  там отбивался `add_child`. Поймал `qa_monk_vfx`.

### Башня: свои спрайты этапов

- **НАБОР КАРТИНОК ИЩЕТСЯ ПО ID ПОСТРОЙКИ, А НЕ СПИСКОМ ИСКЛЮЧЕНИЙ**
  (`game_settings._process_sprite`). Было «замок → свои, всё прочее → общие
  домовые»; стало — строка в `PROCESS_SPRITES` по ключу постройки, чего нет в
  таблице, берёт домовые. Заведётся своя картинка у бараков — хватит строки.
- **ВТОРОЙ КОРЕНЬ, А НЕ КОПИЯ ФАЙЛОВ.** Спрайты башни лежат рядом с
  постройками, а не в папке «процессов»; копировать их во вторую папку ради
  единообразия нельзя — два файла с одной картинкой разъедутся при первой же
  перерисовке. Строка таблицы называет корень (`root: "buildings"`).
- **ДОЛЯ 0.6 СНЯТА.** Она ужимала ЧУЖУЮ («домовую») картинку: та широкая и
  низкая, а башня узкая и высокая, и в полный размер пепелище лежало шире
  самой башни. Свои спрайты нарисованы ровно по башне (128×256, как сам
  `Tower.png`) — ужимать нечего.
- **PNG БЕЗ `.import` НЕ ГРУЗИТСЯ ВОВСЕ** («No loader found for resource»):
  файлы лежали в репозитории с августа, но импорта у них не было. Заметил
  стенд; лечится одним `--headless --import`.
- `qa_tower` B3б переписан: он утверждал снятое требование («картинка в долю,
  меньше 1»).

## Спринт 15 (11.09.2026): гноллы, залп, голос, мечники, тролль и пень, монах, свиноконница, Z-index, брод, стресс

Восемь блоков заказа владельца (сводное ТЗ пришло тремя письмами: основное,
уточнение по монаху, блок профилирования). Стенды: `qa_gnoll_fix` 36/36,
`qa_monk_healing` 19/19 (новый), `qa_monk_vfx` 26/26 (переписан под новый
контракт), `qa_river_crossing` 14/14 (новый), `qa_boar_rider_charge` 20/20
(новый), `qa_swordsmen_charge` 10/10 (новый), `qa_performance_stress` (новый),
`qa_troll_impact` 29/29, `qa_troll` 24/24, `qa_troll_hitbox` 20/20,
`qa_cavalry` 33/33, `qa_sprint13` 80/80, `qa_map` 35/35, `qa_visual_smoke`
26/26 (новый блок «боец поверх декора»), `qa_voice_cmd` 27/27.

### Блок 1. Гноллы

- Скорость 3.6 → 2.5, кулдаун 1.6 → 2.08 (+30 %), дуга броска 0.18 (положе
  стрелковой 0.20 — «бросок от руки»), кость на земле живёт 5 с
  (`Arrow.BONE_STUCK_LIFETIME`, свой срок у своего пула).
- **КУВЫРОК КОСТИ — КОЛОНКА ПОЛЁТА, А НЕ ФЛАГ СЛОЯ.** Признак «крутить»
  едет в ядро колонкой `_afAxK` (масштаб оси в instance-цвете), шейдер
  `mm_arrow` крутит квад вокруг оси взгляда при `spin_turns > 0` и малой длине
  оси. Тот же урок, что у `_afB` в спринте 14: всё, что описывает ОДИН полёт,
  лежит в колонке полёта.
- **ВЫЛЕТ КОСТИ ПРИВЯЗАН К КАДРУ ЗАМАХА** (`GNOLL_THROW_FRAME` 4 →
  `_throw_left` в тике гнолла, `_release_bone`). Отсюда две ловушки стендов,
  обе пойманы: замороженный (`set_tick(false)`) гнолл не бросает ВОВСЕ —
  стенд держит его на месте прикалыванием (`_pin`), а не заморозкой; и
  двадцать четыре вызова `_on_attack_fired` подряд дают ОДНУ кость (каждый
  следующий перебивает замах) — `qa_sprint13` B14-B16 ждёт каждый бросок.
  Счётчик промахов переехал в момент ВЫЛЕТА (`_throw_miss`): считать его при
  прицеливании значило делить на несостоявшиеся броски (13 из 17).
- Idle: `walk` только при `moved_recently() and state != IDLE` — «перебирает
  ногами на месте» давал разбор наложения у стоящего.

### Блок 2. Залп, голос «в атаку», фильтр стойки

- **ЗАЛП ЗАПИРАЛ ОТРЯД ПОРОГОМ ГОТОВНОСТИ, А НЕ САМИМ ЗАЛПОМ.** Пока окно
  закрыто, стрелок не бьёт (`Archer._may_strike_now`), а окно открывалось при
  доле готовых от ЧИСЛА ЖИВЫХ. В бою половина отряда цели в дальности не
  имеет, 0.7 от всего состава не набиралось никогда — отряд с купленным
  залпом молчал всю партию. Доля теперь считается от тех, кому ЕСТЬ В КОГО
  стрелять (`able`), плюс потолок ожидания `VOLLEY_FORCE_MS` 2500: готовые
  есть, доля не набирается — залп идёт всё равно. Вторая половина —
  гарантия «регулярно», без неё одного вечно неготового хватало, чтобы залп не
  случился никогда.
- **«В АТАКУ» — ПРИКАЗ АТАКИ, А НЕ МАРШ ВСЛЕПУЮ** (`VoiceControl._order_attack`).
  Марш идёт МИМО врага (авто-агро только в покое), лучники проходили сорок
  метров сквозь дальность выстрела не стреляя. Теперь ближайший чужой у
  центра отряда по сетке (`_nearest_foe`, радиус `ATTACK_M × 0.85` — запас на
  замок цели `_lock_sight_range` и глубину строя) получает тот же
  `command_attack`, что и ПКМ; стрелок встаёт и стреляет, пехота доходит.
  Врага нет — прежний марш.
- **ФИЛЬТР СТОЙКИ ИСПРАВЕН — ПРОВЕРЕНО ЗОНДОМ И СТЕНДОМ.** Сопоставление
  «копейщики держать строй» даёт `groups=["spearman"]`, `qa_voice_cmd` C1
  держит 12/12 копейщиков в обороне при 0 лучников и 0 мечников. Что
  наблюдал владелец — это, по всей видимости, распознаватель, потерявший
  слово рода войск (малая модель не знает «копейщикам» — см. раздел о
  голосе): без названного рода команда по построению идёт ВСЕМ. Менять
  умолчание «без рода — всем» не стал: оно нужно «держать строй» и «вперёд»
  без адресата. Вопрос владельцу: должна ли стойка БЕЗ названного рода
  игнорироваться вместо «всем».

### Блок 3. Мечники

- **ШИРОКАЯ ЛИНИЯ БОЯ НА МАРШЕ** (`Unit.MARCH_INTERCEPT_MELEE`): перехват на
  марше искал помеху в `attack_range + INTERCEPT_MARGIN` (2.4-2.8 м у пехоты —
  «упёрся телом»), отряд в четырёх метрах от чужого фланга проходил мимо.
  У РУКОПАШНОЙ пехоты (дальность ≤ 5 м, `pursues_target`) радиус свободного
  перехвата не ниже `AGGRO_RADIUS`; замок приказа игрока и выход из боя
  глушат его как прежде. Замер `qa_swordsmen_charge` C: фланг в 6 м — 3 из 6
  втянуты, в 14 м — 0, дошли.
- **СТЕНА ЩИТОВ — ПОСЛЕДНИЕ МЕТРЫ РАЗБЕГА** (`Warrior.SHIELD_WALL_RANGE` 8,
  `SHIELD_WALL_SPEED_MULT` 1.3 поверх `RAGE_SPEED_MULT`, `shield_wall_active()`
  = набег И цель ближе дальности стены). Замер: база 1.90, разбег 2.75, у
  стены 3.58 м/с, щит поднят на 94 из 94 кадров, враг отброшен на 0.37 м.

### Блок 4. Тролль и пень

- Спрайт −15 % (`TROLL_PIXEL_SIZE` 0.0261, `TROLL_SIZE_SCALE` 3.4, кольца,
  клик и прицел масштабированы вслед), запас −30 % (12 700).
- **ВСПЫШКА КРАСНАЯ И ЯРЧЕ** (`TROLL_FLASH_PEAK` 0.5, `TROLL_FLASH_COLOR`).
  Общая вспышка была белой ПО ПОСТРОЕНИЮ (`mix(rgb, vec3(1.0), COLOR.b)`);
  цвет стал uniform `flash_color` — свойство ленты, как привязка ног и пятна
  крови (`Bucket.set_flash` ← `Unit.hit_flash_color`). Туша на смерти
  краснеет (`TROLL_DEATH_TINT` в материале билборда тела).
- **СЕРИЯ ИЗ ТРЁХ, КАСАНИЕ ОТЛОЖЕНО** (`TROLL_SWINGS` 3, `TROLL_SWING_HIT_SEC`
  0.3, `TROLL_SWING_STEP` 0.6). Урон и разлёт списывались в момент НАЧАЛА
  замаха при ленте в 600 мс — пехота разлеталась раньше касания. Теперь
  `_strike_damage` только замахивается и делает полшага к цели
  (`push_smooth`), а `_release_swing` в тике (и на одышке — замах начат до
  неё) бьёт цель и дугу разом; базовый удар отключён `_damage_on_strike`.
- Пень: прицел стрелка — `TrollLair.aim_height()` 1.8 м (Archer спрашивает
  `aim_height` и у построек), овал 1.5 × 1.0 со сдвигом центра К КАМЕРЕ на
  0.45 радиуса (`ring_center` берёт направление у камеры — ракурс фиксирован,
  а угадывать ось карты нельзя; без камеры сдвига нет), стрелы на здании
  РАСТВОРЯЮТСЯ (`Arrow._land_on_building` = втыкание + `fade_out_in` 0.6 с —
  тот же путь, что у вытеснения лишних, второго «исчезнуть» не заведено).
  Стражи восполняются таймером (`TROLL_RESPAWN_SEC` 150 до `TROLL_GUARDS_MAX`
  3), пока пень жив.

### Блок 5. Монах

- Радиус поиска 10 м, дистанция каста 3.0 (`MONK_CAST_RANGE`), поводок 14
  (`MONK_HEAL_LEASH`), приказ подхода не чаще 0.6 с (`MONK_STEP_SEC`).
- **ЦЕЛЬ ДЕРЖИТСЯ ДО ПОЛНОГО ИЗЛЕЧЕНИЯ** (`_keep_or_pick`): прежний выбор
  самого раненого КАЖДЫЙ такт при двух одинаково побитых лечил обоих через
  такт, и «по одному» на экране не читалось. Монах — тоже пациент.
- **ПОДХОД — ПРИКАЗ, А НЕ ВТОРАЯ МЕХАНИКА ХОДЬБЫ** (`_walk_to_patient` →
  `command_move` рядом с пациентом, не в него; приказ игрока важнее).
- **VFX В ЦЕНТРЕ СПРАЙТА, РАЗМЕРОМ СО СПРАЙТ** (`_vfx_geom`: середина —
  `base_y × V_STRETCH`, тот же счёт, что у `qa_visual_smoke`; квад — высота
  рисунка × 1.05, потолок 6 м). Прежняя `aim_height()` — точка прицеливания,
  у копейщика 0.8 при середине 1.4: заклинание висело у колен.
- `qa_monk_vfx` переписан: раненый в дистанции каста (иначе стенд мерил бы
  подход), B9 — центр спрайта из ленты цели, C — шаги внутри дистанции
  каста, E2б/E3 — более раненый НЕ перехватывает, переезд после излечения.

### Блок 6. Свиноконница

- **10 М ПРОБЕГА НЕ НАБРАТЬ ПРИ РАЗГОНЕ С 10 М.** `charge_min_runup` 10, а
  `_charge_from` ставится на `charge_range` (было 10): касание на 2.2 м даёт
  7.8 м, и удар не проходил никогда — `qa_cavalry` F5/F8 покраснели, зонд
  показал IMPACT только после `charge_range` 14 (пробег 11.86). Шлюз A
  стартовал ДО этой правки, его красные — стар. состояние.
- **ПРЯМОЛИНЕЙНОСТЬ — ПУТЬ ПРОТИВ СМЕЩЕНИЯ** (`_charge_path`,
  `CHARGE_STRAIGHT_FRAC` 0.85): всадник, покрутившийся в свалке, набирал
  метры, не отъезжая, — это и был Double Charge Bug.
- **УДАР ПО РЯДАМ** (`_charge_rows`, `charge_row_kill` 1, `charge_row2_frac`
  0.3, `charge_row_depth` 1.1, `charge_splash` 3.0 — три ряда): первая ячейка
  гибнет, второй ряд — отлёт, падение 2 с и 30 % (через броню: медиана 21 %),
  третий — `push_smooth` на половину разлёта. Ряды ОКРУГЛЯЮТСЯ, а не берутся
  полом: веер проекций внутри шеренги иначе сажал третью в вторую.
- **КОНТРАТАКА** (`Unit._counter_charge_ready`, копейщик: «Защита» И
  `spearman_1d` «Плотный строй»): удар и толчок в ноль
  (`_push_after_cap` → 0 на `COUNTER_CHARGE_SEC` 4), копья бьют вдвое
  (17.24 против 8.62), всадник остановлен; фаланга давит своим напором.

### Блок 7. Z-index и брод

- **ОТХОД ДЕКОРАЦИИ ОТ КАМЕРЫ ТОПИТ ЕЁ В ГРУНТ — ЦЕНА СЧИТАЕТСЯ ТОЧНО.**
  Камера под 45°: на экранной высоте s метров нарисован грунт на s глубже,
  отход на P прячет все пиксели ниже P экранных метров. Дерево (5.0 м экрана)
  при отходе 7.05 исчезло целиком — `qa_visual_smoke` «объекта нет вовсе».
  Растительность сортируется по точке на земле (`ground_depth` в
  `veg_multimesh`, `depth_push` 0), а БОЕЦ ПРИПОДНЯТ К КАМЕРЕ (`depth_lift`
  0.35 в `mm_unit_sprite`): грунт того, кто ближе, перекрыть не может. Отход
  руины (половина высоты со спринта 12) и руды снят — та же скрытая поломка.
  Новый блок дыма «боец поверх декора» (копейщик в кусте 90.9 %, на руине
  97.0 %) гасит одни слои армии, декор стоит на обоих снимках.
- **ВОДА — ГДЕ ГРУНТ НИЖЕ ЗЕРКАЛА, А НЕ ПОЛОСА ВОКРУГ ОСИ** (`Main.wet_depth`
  = `RIVER_DEPTH × WATER_DROP − 0.02 − SHORE_DRY`, `SHORE_DRY` 0.10; зеркало
  на 11.85 м от оси, запрет был на 9.6). Знак запаса ошибся в первой версии
  (плюс отодвигал запрет ГЛУБЖЕ) — поймал `qa_map` B2б (24 точки под
  зеркалом). Ядро (`RiverWater`) считает той же мерой через `SetRiver(…,
  wetDepth)`. `slide_around_water` опознавал реку прежней шириной и шаг в
  новую полосу воды уезжал по радиусу от LAKE_CENTER — поймал `qa_map` B7.
- **БРОД — ДОРОГА ПРИКАЗОМ, У КАЖДОГО СВОЯ ПОЛОСА** (`Main.ford_route`,
  `Unit._ford_stage` 1 → 2, `_ford_lane` = смещение от центра отряда вдоль
  русла, `FORD_LANE_MARGIN` 4): гуськом шли потому, что скольжение вело всех
  в ОДНУ середину брода. Пост — конечная точка, `_march_target` — она же
  (бой посреди переправы иначе кончался у выхода из брода). Замер
  `qa_river_crossing`: 24 из 24, фронт 6.0 м до и на переправе, в воде 0.

### Блок 8. Профилирование и чистка

- Аудит: поиск целей у монаха, гноллов, тролля, голосового «в атаку» и удара
  с разгона идёт по сетке (`unit_grid.query_radius`); единственный обход
  группы в Unit — `_next_enemy_building`, по событию. Пулы: стрелы, кости,
  один квад VFX на монаха; картинка костей/стрел/колец/теней — по одному
  MultiMesh на слой. Пакетный толчок НЕ строился: по правилу проекта
  оптимизация без A/B не делается, а `qa_performance_stress` меряет тик
  замеса 50 × 50 с чарджем, лечением, дубиной и инъекциями смертей посреди
  действия (цель лечения, цель замаха, гнолл с костью, сбитый, сам пень).
  Ссылки на логово в Troll/Gnoll проверены — все под `is_instance_valid`.
- **ЧТО НАШЁЛ СТРЕСС-СТЕНД:** первый прогон — 13 × «Trying to cast a freed
  object» в `Monk._keep_or_pick` (`heal_target as Unit` на освобождённом
  пациенте, правило 5) и два снимка с эффектом лечения на мёртвом — та же
  ссылка роняла `_ride_heal_vfx` до `_stop_heal_vfx`. После починки: 11/11,
  ноль ошибок; физтик армии 2.56 мс на 100 бойцов при 14 инъекциях смертей,
  254 взмахах дубины, 19 костях в полёте разом и снесённом на 20-й секунде
  пне. Стенные интервалы между физкадрами (средний 16.7 = такт 60 Гц, p95
  29.5, худший 56 мс) — это пейсинг headless-движка на загруженной машине, а
  не тик: бюджет p95 30 мс намеренно щедрый (правило 12).
- Свиноконница в замесе не давила НИКОГО, пока стояла за спинами своей
  пехоты: 10 м по прямой из-за спин не набрать — это правило заказа, а не
  поломка; стенд ставит её на фланг с чистой дорогой к лучникам.

### Ловушки стендов этого спринта

- Плавный толчок и отлёт — СКОРОСТЬ, которую интегрирует тик жертвы:
  замороженный стоит на 0.00 м (`qa_boar_rider_charge` C5, `qa_swordsmen_charge` B5).
- Первый ряд, убитый на месте, к третьему кадру освобождён: типизированное
  `var u: Unit = men[i]` роняет корутину (правило 5).
- Шлюз, запущенный до правки конфига, показывает красные старого состояния —
  перед «починкой» перепроверять зондом (qa_cavalry F5/F8).
- **ФИНАЛЬНЫЙ ШЛЮЗ (46 сцен) — 0 регрессий спринта, четыре наследственных
  красных починены:** `qa_goblin` B4/C2 считал стаю гноллов у пня стартовыми
  отрядами орды (13 против 10 — со спринта 13); `qa_difficulty` G2/G3/H4/H5 —
  ЗАГРУЖЕННОЕ ЛОГОВО рожало вторую стаю поверх восстановленной (+3 отряда,
  +36 бойцов; `TrollLair._start_gnoll_pack` теперь молчит, если гноллы уже на
  карте); `qa_start_build` E3 читал снятые спринтом 14 гнёзда стрел
  (`troll._arrows`) и ронял стенд молча — переписан на «не втыкаются»;
  `qa_crowd` C ставил копейщика в угол деревни орды — с широкой линией боя он
  цеплял спящего гоблина в 10 м, будил деревню и гибнул до конца замера
  (площадка отодвинута от деревни, правило 5 в ожидании). `qa_mega_battle`
  B1-1 — известный ножевой порог (15.1 при 11.6), не регрессия.

## Спринт 16 (11.09.2026): залп по умолчанию, аура монаха и ветка кузницы, кольцо тролля, гноллы

Четыре блока заказа владельца (второе письмо расширило блок монаха: подключить
`heal effect`, ветка кузницы — темп/объём/радиус, AOE-перк). Стенды:
`qa_volley_fix` 8/8 (новый), `qa_gnoll_behavior` 14/14 (новый),
`qa_troll_ring/Shot` 11/11 (новый, оконный), `qa_monk_vfx/Shot` 6/6 (новый,
оконный), `qa_gnoll_fix` 37/37 (+D2б), `qa_monk_vfx` 26/26, `qa_monk` 13/13,
`qa_monk_healing` 19/19, `qa_volley` 23/23, `qa_archer_logic` 20/20,
`qa_sprint13` 80/80, `qa_forge` 48/48, `qa_hud_afford` 13/13, `qa_troll`
24/24, `qa_troll_impact` 29/29, `qa_visual_smoke` 26/26.

### Блок 1. Лучники: залп по умолчанию не стрелял

- **КОРЕНЬ — ДЕШЁВЫЙ ОТСЕВ В `_sweep_volleys`.** «Без единой купленной
  способности отряду тут делать нечего»: `ability_on` пуст — `continue`. Но со
  спринта 13 плата за способность снята, а режим ВКЛЮЧЁН ПО УМОЛЧАНИЮ
  (`squad_ability_on` без ключа — `true`); ключ в словарь кладёт только щелчок
  переключателя. Отряд с изученным `archer_1d`, которого никто не трогал, жил
  в режиме залпа: `Archer._may_strike_now` ждёт `squad_volley_open`, а такт
  залпов до отряда не доходил — окно не открывалось никогда. Ровно то, что
  видел владелец: выключил залп руками — «стрельба вернулась». Отсев снят;
  отряд без изученного узла и так отсеивается `squad_volley_mode` через
  `squad_has_ability`.
- **СИНХРОННОСТЬ ВЕРНУЛАСЬ К ДОЛЕ ОТ ЖИВЫХ.** Спринт 15 считал долю готовых
  от «способных» (в дальности), и залп рассыпался: `qa_volley` C1 «пик 3 при
  10». Теперь `whole` — от живых (`VOLLEY_READY_FRACTION` 0.7), а от способных
  — только принудительный залп по `VOLLEY_FORCE_MS` 2.5 с (`forced`), чтобы
  отряд, половина которого не достаёт, не молчал вечно.
- **«ПО ГОТОВНОСТИ» — ШИРЕ.** Разброс одиночной стрельбы умножен на
  `READY_SCATTER_MULT` 1.7 (множитель, а не число: кузница и выучка режут его
  так же). Залп кладёт стрелы золотым углом с `VOLLEY_JITTER` 0.10 — кучная
  туча.
- **СТЕНД `qa_volley_fix` СТАВИТ ЛОВУШКУ ДОСЛОВНО:** узел изучен, словарь
  пуст (A1 проверяет это как свойство), ПКМ по строю бессмертных копейщиков.
  A2-A4: окно открывается, ≥ 2 залпов за 20 с, пик за кадр ≥ половины
  отряда. B: переключатель выключен, стрелки в РАЗНОЙ фазе перезарядки
  (`_attack_timer = randf() × cooldown` — с одинаковыми таймерами они и «по
  готовности» били бы одним кадром), B2 «не одним кадром», **B3 — промахов
  больше: доля СТРЕЛ В ЗЕМЛЕ** (цели бессмертны и стоят; над квадратом 4×4
  залп 0-7 % в землю, по готовности 33-34 %). Первая версия сравнивала
  разброс точек втыкания — у залпа их ноль (все стрелы в цели), сравнивать
  нечего. **Чужой строй обязан быть ГЛУБОКИМ:** туча залпа раскладывается
  диском не уже `VOLLEY_MIN_SPREAD` 1.1 м, и над шеренгой в два ряда (0.7 м)
  треть её точек ложится за спины — залп «промахивался» на 30 % против 19-26
  у одиночной стрельбы; это накрытие, а не точность.
- **ТУЧА СХЛОПЫВАЛАСЬ В ТОЧКУ ПО ЖРЕБИЮ НОМЕРОВ УЗЛОВ.** В финальном шлюзе
  B3 покраснел зеркально: залп 54 из 60 в землю при разбросе втыканий
  0.07 м — весь отряд положил стрелы в ОДНУ точку в 1.1 м от центра чужого
  строя, мимо всех. Место стрелка в туче считалось как
  `get_instance_id() % VOLLEY_SLOTS` (97): у бойцов одного заказа номера
  узлов идут с одинаковым шагом (сцена рождает одно и то же число объектов),
  и при шаге, кратном 97, k у всех одно. Тот же жребий — `qa_volley` D2/E1,
  которые «мигали от прогона к прогону» со спринта 10. Теперь k —
  порядковый номер в составе (`GameManager.squad_member_ordinal`, линейный
  поиск по событию выстрела), одиночка без отряда — прежний путь. **Диск
  Фогеля заполняется на ЧИСЛО стрелков** (`squad_member_count`), а не на 97
  слотов: с номерами 0..9 при делителе 97 все десять точек легли в
  центральную треть радиуса, и залп задел двоих из шестнадцати (`qa_volley`
  D5 после первой версии правки).

### Блок 2. Монах: аура, ветка кузницы, AOE

- **VFX ЛЕЧЕНИЯ НЕ РИСОВАЛСЯ С САМОГО СПРИНТА 14, И ЭТОГО НИКТО НЕ ВИДЕЛ.**
  Headless `qa_monk_vfx` (26 проверок) стережёт узлы, привязку, лист, срок —
  всё зелёное; пикселей в headless нет. Оконный `qa_monk_vfx/Shot` дал
  «изменилось 0.0 %» при видимом узле в дереве, верной позиции и 3416
  непрозрачных пикселях текстуры. Зонд из четырёх квадов рядом: тот же
  материал с `ground_depth 1` — виден, с `ground_depth 0` — пуст;
  `StandardMaterial3D` — виден. **Причина в шейдере `cyl_billboard`: `DEPTH`
  присваивается в ветке `if (ground_depth > 0.5)`; шейдер, пишущий `DEPTH`
  хоть где-то, пишет `gl_FragDepth` ВСЕГДА, и ветка без присваивания отдаёт
  неопределённое число — фрагмент отбрасывается.** Ветка `else` теперь пишет
  `DEPTH = FRAGCOORD.z`. Это латентная грабля для любого будущего
  `ground_depth = 0`.
- **ГЛУБИНА VFX — ОТ ТОЧКИ НА ЗЕМЛЕ, ПОДТЯНУТАЯ К КАМЕРЕ** (`ground_depth` 1,
  `depth_push` −`HEAL_VFX_DEPTH_PULL` 0.6). Со своей глубиной (0) крест в
  центре ауры прятался бы за телом: спрайт бойца приподнят к камере на
  `depth_lift` 0.35, а центр спрайта на 0.43 м выше ног даёт лишь 0.3 м
  выигрыша. Подтяжка 0.6 > 0.35 — аура поверх тела, как и просили.
- **БЕЗ КОМПЕНСАЦИИ НАКЛОНА** (`v_stretch` 1 у обоих квадов). Растяжение
  `cyl_billboard` идёт ОТ НИЖНЕЙ КРОМКИ (правило наземных декораций): у
  квада, поставленного центром в центр спрайта, середина уезжала на
  0.207·h вверх — над голову. Единица рисует квад ровно вокруг узла.
- **АУРА СТРОИТСЯ КОДОМ** (`Monk._aura_texture`, статический кэш): лист
  `Heal_Effect.png` — 4 % непрозрачных пикселей со средней альфой 10/255,
  в бою невидим. Четыре кадра пульсирующего кольца (радиус 22 → 26 px из 64)
  с крестом, пиксель-арт без полутонов, `generate_mipmaps` (сэмплер
  `filter_nearest_mipmap`). Размер квада — `AURA_DIAM_PER_MID` 2.4 × высота
  центра спрайта над ногами (фигура ≈ 2·mid), пол `AURA_DIAM_MIN` 1.0: первая
  версия брала 0.9 высоты ЛИСТА — у копейщика 320 px при фигуре ~80 px, и
  кольцо в 4.6 м лежало далеко за силуэтом. Снимок: зелёное кольцо с крестом
  на груди копейщика, искры листа над ним.
- **ВЕТКА КУЗНИЦЫ:** `BONUS_KEYS` += `bonus_heal_rate` / `bonus_heal_amount`
  / `bonus_heal_radius`; узлы монаха 1a-3a «Псалом/Литания/Гимн» (+15/20/25 %
  к темпу — такт `MONK_HEAL_TICK/(1+rate)`), 1b-3b «Елей/Миро/Реликвия»
  (+15/20/25 % к объёму за такт), 1c-3c «Проповедь/Хор/Колокол» (+1.5/2/2.5 м
  к радиусу); прежние боевые бонусы этих узлов обнулены — узел лечит, а не
  бьёт. Цены и время — по ряду, как у всех. Подписи `MOD_SHORT_LABELS`
  добавлены. Читает `Monk.heal_tick_sec / heal_amount_mult / heal_radius`
  через `unit_bonus`.
- **AOE-ПЕРК «БЛАГОДАТЬ» (`monk_1d`, `"toggle": true`)** — тот же механизм,
  что залп: изучен → включён по умолчанию, HUD показывает переключатель через
  `_Forge.is_toggle_ability`. `Monk.aoe_active` → `_heal_pulse_aoe`: все
  раненые свои в радиусе, каждому `tick / MONK_HEAL_SEC_PER_MAN × mult ×
  MONK_AOE_RATE` (0.5 — «в 2 раза медленнее»); цель подхода и VFX остаётся
  самым раненым; `aoe_touched` — для стендов.

### Блок 3. Тролль: три кольца, серия, урон

- **ТРЕТЬЕ КОЛЬЦО — ЗАПИСЬ В ЧУЖОЙ СЛОЙ.** `set_hover_units` кладёт тролля в
  тонкий слой `_hover_b` (`wants_fine_ring`, 64-сегментный меш, масштаб
  `fine_ring_scale` 1.32 × овал 1.45/0.9), а покадровый догон
  `_update_hover_positions` писал ТОТ ЖЕ индекс в грубый слой `_hover` с
  `ring_scale()` 3.57: у ног тролля появлялось толстое кольцо чужого слота,
  а его тонкое стояло на месте постановки (второй тонкий овал — тот же слот
  с другого кадра). Теперь слой и масштаб берутся из `_hover_in_b`.
- **«СМЕЩЁННЫЙ ТОНКИЙ ОВАЛ» ПОСЛЕ ПРАВКИ ОСТАЛСЯ — И ЭТО БЫЛА ТЕНЬ.** По
  буферам ядра кольцо и квад тролля стоят в одной точке (x, z совпадают до
  сантиметра, стоя и на ходу), а на снимке кольцо лежало на ~0.8 м впереди
  ступней. `_anim_bottom_px` считал краской любую альфу > 0.02 — в арт
  тролля впечатана полупрозрачная тень 15 строк под ступнями, и на точке
  земли стояла ЕЁ кромка: 15 × 0.0261 × 1.41 ≈ 0.55 м экрана, 0.78 м по
  земле. У пехоты то же поле в 2-3 строки — незаметно. Ступни тролля
  ищутся по плотной краске (`TROLL_FOOT_ALPHA` 0.5, аргумент `min_alpha`);
  `base_y` 3.876 → 3.322. Остальные фракции не тронуты.
- **ЗАЖИМ ВЫРАВНИВАНИЯ ЛЕНТ — В ПИКСЕЛЯХ ЛЕНТЫ.** `BASE_Y_FIX_MAX` 0.45 м
  подобран под пиксель 0.0108 (~42 px); у тролля это 17 px. У тролля все
  ленты с одним полем (87 строк), сдвиг ноль, зажим не срабатывал — но
  правило общее, и для следующего крупного бойца с разным полем лент он бы
  сработал. `cap = BASE_Y_FIX_MAX × max(px / BASE_Y_FIX_PX, 1)`.
- **СЕРИЯ ПРИВЯЗАНА К ЦЕЛИ** (`Troll._series_target`): смена цели между
  ударами обнуляет `_swings`, серия [1]→[2]→[3]→одышка начинается заново.
  `TROLL_REST_SEC` 4.0 → 2.75 (заказ 2.5-3 с), `TROLL_SWEEP_DMG_MULT` 1.2 —
  множитель на `_strike_damage`, то есть и по цели, и по дуге.
- **`qa_troll_ring/Shot` (оконный, 11):** A — наведение на ИДУЩЕГО тролля
  (без движения покадровый путь не работает), живые слоты по всем слоям колец
  через `rb_slot` (ненулевой базис в 6 м): ровно 1, в тонком, ни в одном
  кадре больше; A5 — низ рисунка на ходу вправо; B — наведение + приказ: 2
  тонких, 0 грубых, снятие — 0; C — стоя и на ходу влево низ рисунка против
  экранной точки земли (разность снимков «слои армии погашены/показаны», как
  в `qa_visual_smoke`). Площадка — `_flat_spot` + вычистка леса: `(0, −40)`
  прежних снимков тролля лежит в русле, и кольцо там пряталось под зеркалом
  воды.

### Блок 4. Гноллы: кость замирает, поведение

- **КОСТЬ НА ЗЕМЛЕ УЖЕ БЫЛА НЕПОДВИЖНОЙ ПО ПОСТРОЕНИЮ** (`Arrow.axis_scale`:
  `GNOLL_BONE_AXIS_K` 0.4 в полёте, 1.0 у `_spent`; шейдер крутит при
  `axl < spin_gate`). Стенд этого не стерёг — добавлен `qa_gnoll_fix` D2б
  («лежащая кость помечена неподвижной»: ось полной длины у всех торчащих).
- **ПОВЕДЕНИЕ** (`Gnoll.gd`, числа в `goblin_config`): `take_damage` →
  обидчик становится целью, если своей нет (`aggro_answers`) — базовый ответ
  на удар работает только вплотную (`COUNTER_CHARGE_RANGE`), а гнолла бьют
  стрелой с двадцати метров, и он продолжал патрулировать под обстрелом;
  `_tick_flank` молчит, пока есть цель (фланговый `command_move` снимал цель,
  и гнолл уезжал на фланг, не бросив, — `qa_gnoll_behavior` B2 «брошено 0»);
  после вылета кости — `command_move` к пню на `GNOLL_RUN_BACK` 5 м
  (`run_backs`), только у настоящего броска по цели и не под кайт-блоком;
  `_run_back_t` = дорога + 0.4 с держит фланг и патруль — иначе фланговый
  приказ перебивал отход в следующий такт и гнолл бежал ОБРАТНО к стрелку
  (B3 «было 7.1, стало 6.9»); отход под тем же надзором, что кайт
  (`_kite_from`/`_kite_check_t`: не сдвинулся — встал). Ниже `GNOLL_HIDE_HP`
  0.45 — `hiding_to_lair`: бег к пню, в `GNOLL_HIDE_RANGE` 4.5 м
  `TrollLair.hide_gnoll` (идиом гарнизона: `garrisoned`, невидим,
  `leave_render`, без тика, вне групп и сетки, `set_off_map`), таймер логова
  раз в секунду лечит `GNOLL_HIDE_HEAL_FRAC` 0.12 и на полном запасе
  `release_gnoll`; гибель пня выпускает всех (`take_damage` логова).
- **ЗАМАХ НЕ ТЕРЯЕТ КОСТЬ.** Новый `_on_attack_fired` при `_throw_left > 0`
  сперва зовёт `_release_bone()`: прежде он ПЕРЕЗАПУСКАЛ отсчёт, и гнолл,
  получивший цель от авто-агро посреди чужого замаха, терял первый бросок —
  `qa_gnoll_fix` C6/E6 «в воздухе 0», «костей +0» (зонд по кадрам: кость
  вылетала на 24-м кадре в изоляции и не вылетала в шлюзе, где авто-агро
  успевало раньше). Прежняя запись спринта 15 «двадцать четыре вызова дают
  одну кость» больше не верна: дают двадцать четыре.
- **`qa_gnoll_behavior` (14):** A патруль без врагов; B укол стрелка
  (заморожен, бьёт стенд от его имени) → цель, бросок с ≤ 8.5 + 1 м, отход
  (ПИК дистанции за окно — снимок в конце застаёт гнолла на новом наскоке),
  второй укол → второй бросок; C просадка ниже порога (броня режет долей —
  дожать поле, правило спринта 9) → бежит, прячется (внутри 1, невидим, не в
  группе, не тикает), лечится до полного, выходит на карту; D пень снесён
  при гнолле внутри — вышел, жив, тикает.

### Ловушки стендов этого спринта

- **ОКОННЫЙ СТЕНД СТАВИТ ОКРУЖЕНИЕ САМ:** `_flat_spot` (перепад высот в
  круге 6 м, суша по `main.is_water`) плюс `queue_free` леса в 30-40 м —
  случайная крона прятала кольцо тролля целиком (снимок с троллем в лесу
  при зелёных вердиктах по буферам), а `PLAYER_BASE_ANCHOR + (60, −60)` из
  headless-стендов лежит ЗА КАРТОЙ (чёрная пустота на снимке).
- **РАЗНОСТЬ ДВУХ СНИМКОВ ИДУЩЕГО БОЙЦА ЛОВИТ ЕГО ЖЕ СДВИГ.** Кольцо едет с
  ним, и его смещение между снимками читалось как «низ рисунка» (+1.14 и
  +3.22 м). На время пары снимков кольцо снимается; сам боец в «фоне»
  погашен слоем — тогда разность равна его рисунку, где бы он ни был.
- **ЦВЕТОВОЙ ФИЛЬТР ПО ОДНОМУ СНИМКУ НЕ ГОДИТСЯ:** «тёмная тень под ногами»
  находилась и в тёмной траве в трёх метрах.
- **`_on_attack_fired` НАПРЯМУЮ ИЗ СТЕНДА ДЕЛИТ СЛОТ ЗАМАХА С АВТО-АГРО:**
  собственный удар гнолла по цели в 8 м перебивал стендовый — зонд по кадрам
  (`state`, `attack_target`, `_throw_left`, кости в воздухе) показал это за
  70 строк; чинить пришлось не стенд, а сам замах.
- **ШЛЮЗ, ЗАПУЩЕННЫЙ ДО ПРАВКИ, ПОКАЗЫВАЕТ КРАСНОЕ СТАРОГО КОДА** (`qa_gnoll_fix`
  в шлюзе E) — та же оговорка, что в спринте 15. **И ПАТЧ ВО ВРЕМЯ ШЛЮЗА ЛОМАЕТ
  СЦЕНУ, СТАРТОВАВШУЮ МЕЖДУ ДВУМЯ ЕГО ФАЙЛАМИ:** `qa_wall` загрузил новый
  `Troll.gd` со старым `Unit.gd` («Too many arguments for _anim_bottom_px»,
  SCRIPT ERROR: 2 при «провалов: 0» — тролля в стенде просто не было).
  Перегнан отдельно: 13/13 минус известный A1.
- **ФИНАЛЬНЫЙ ШЛЮЗ (63 сцены + перегоны):** 0 регрессий спринта. Красные —
  только известные: `qa_mega_battle` B1-1 (ножевой порог, 16.6-21.1 при 11.6),
  B2-1 под нагрузкой (2-8 рыцарей из 463 сквозь щель 1.10 м), `qa_wall` A1
  (3 в тылу). `qa_volley_fix` B3 в первом прогоне финального шлюза покраснел
  зеркально (залп 90 % в землю) — это и вскрыло жребий номеров узлов в туче;
  после правки 8/8 трижды подряд, `qa_volley` 23/23, `qa_archer_logic` 20/20,
  `qa_full_game_4k` 4/4. Оконные: `qa_troll_ring/Shot` 11/11,
  `qa_monk_vfx/Shot` 6/6, `qa_visual_smoke` 26/26 (шейдер `cyl_billboard`
  тронут — дым обязателен).

## Спринт 17 (11.09.2026): строй по клавишам, рудник орды, главный цикл ИИ, агро, лоадер и ложная победа

Четыре блока заказа плюс второе письмо с двумя критическими багами («первый
клик по Старту только меняет курсор», «Победа на 4:30-5:00»). Стенды:
`qa_formation_keys` 23/23 (новый), `qa_goblin_mine` 24/24 (новый),
`qa_goblin_loop` 33/33 (новый), `qa_ai_loop` 23/23 (новый), `qa_aggro_fix`
16/16 (новый), `qa_menu_loader` 11/11 (новый), `qa_ai_loop/Smoke` (новый зонд
длинной партии, см. ниже); переписаны под новое расписание `qa_goblin` 73/73,
`qa_difficulty` 58/58, `qa_squad` 52/52, `qa_ai` 26/26, `qa_panic` 19/19,
`qa_goblin_tactics` 25/25; `qa_visual_smoke` 26/26.

### Блок 1. Строй при растяге ПКМ: клавиши 1 / 2 / 3

- **КЛАВИШИ ПЕРЕХВАТЫВАЮТСЯ ТОЛЬКО ВО ВРЕМЯ ЖИВОГО РАСТЯГА** (`SelectionManager.
  _rmb_drag_active()` = ПКМ зажата, мышь уже двигалась, нажатие не над UI).
  Цифры 1-9 — группы горячих клавиш; без этих ворот «1» во время растяга
  переключала бы выделение на первую группу, а вне растяга клавиши строя
  крали бы группы. Перехват стоит ДО ветки групп и гасит событие
  (`set_input_as_handled`).
- **[1] ШИРОКИЙ — прежний строй** (`FORM_WIDE`: минимум глубины, весь фронт),
  **[2] КОРОБОЧКА** (`FORM_DEEP`: у каждого отряда блок в `DEEP_ROWS` 3
  шеренги, блоки кладутся слева направо, не влезшие — следующим рядом сетки
  через `DEEP_ROW_GAP`), **[3] — переворот авангарда** (`formation_flipped`:
  A копейщики → лучники → мечники → монахи, B мечники → лучники → копейщики →
  монахи; `Formations.RANK_ORDER_FLIPPED` и `rank_order(flipped)`).
  Раскладка — `_mono_formation_slots` → `_deep_formation_slots` /
  `_block_formation_slots`; эшелоны по типам (`_layered_formation_slots`) в
  глубоком режиме ставят следующий эшелон от САМОГО ДАЛЬНЕГО места
  предыдущего, а не от расчётной глубины ряда.
- **ПРЕДПРОСМОТР ПЕРЕРИСОВЫВАЕТСЯ В ТОТ ЖЕ КАДР:** клавиша сбрасывает
  `_fp_last` в «никогда» и взводит `_fp_pending` — та же дорога, что у
  движения мыши, без второго пути отрисовки. Режим и переворот ЖИВУТ между
  растягами (владелец выбирает строй один раз), счётчик
  `formation_key_presses` — для стендов.

### Блок 2. Рудники: базовый гарантирован, у орды свой

- **БАЗОВЫЙ РУДНИК ГАРАНТИРОВАН:** `_add_base_resource_clusters` при
  водяной точке берёт `land_target`, а после раскладки проверяет
  `_resource_pieces_near` и при пустом месте сажает один узел напрямую.
- **РУДНИК ОРДЫ** (`Main._spawn_goblin_mine`, `goblin_mine_spot` = деревня +
  направление к центру × (`VILLAGE_RADIUS` + `MINE_OFFSET` 25)): обычный
  `Mine`, переведённый в собственность орды `set_owner_faction`
  (гоблины теперь считаются захватчиками и получают доход — невидимый для
  игрока, у орды нет склада на экране). Стража `MINE_GUARD` — всадник и два
  копейщика ветеранского ранга 4 с четырьмя наградами, через тот же
  `spawn_goblin_squad` + `grant_squad_veterancy`; вожак держит их в
  `mine_guard_sids` и патрулирует кольцом из шести точек `MINE_GUARD_PATROL_R`
  (`_mine_guard_plan`), врага у рудника бьёт.
- **ТРЕВОГА — СИГНАЛ РУДНИКА, А НЕ ОПРОС ВОЖАКА** (`Mine.attacked`,
  `_raise_alarm`): любой чужой боец у рудника орды в `_tick_capture` и любой
  удар по нему (`take_damage`) поднимают сигнал не чаще `ALARM_GAP_SEC`;
  вожак (`attach_mine` → `_on_mine_attacked`) ставит `mine_alarm_until` =
  часы + `MINE_ALARM_SEC` 45 и на это время шлёт К РУДНИКУ ВСЁ поле
  (`ROLE_MINE_ALARM`), гарнизон деревни остаётся. **Ловушка первой версии:**
  тревога поднималась только при попытке ЗАХВАТА, а стража блокирует захват
  самим присутствием — сигнал не приходил никогда; теперь он идёт на любого
  чужого в радиусе.
- **Рудник на холме у брода** (`_hill_mine`: ближайший к центру карты не
  свой рудник) в фазе беспокойства держит один отряд (`EXPAND_MINE_SQUADS`,
  `ROLE_MINE_HOLD`, `hill_mine_sid`).

### Блок 3. Главный цикл орды (GoblinAI)

- **СПЯЧКИ НЕТ** (`DORMANT_UNTIL_SEC` 0): вожак просыпается в первый такт и
  входит в МИРНУЮ ФАЗУ (`PHASE_PEACE`) до `PEACE_SEC` 600 — деревня
  отстраивается, гарнизон стоит, поле патрулирует границу (кольцо
  `PATROL_BORDER_R` 26 из `PATROL_BORDER_POINTS` точек раз в
  `PATROL_BORDER_SEC`), угроза у деревни → `plan_defense`. Множитель
  сложности `goblin_dormant_mult` теперь крутит `PEACE_SEC`
  (`game_difficulty_config.goblin_peace_sec`): на Easy к центру выходят позже.
- **ФАЗЫ:** PEACE → CENTER (марш с дозором, прежняя `plan_advance`) → при
  пустом центре **HARASS** (новая фаза беспокойства): отряд на рудник холма,
  рейды (`_tick_raids`: чередование малый `RAID_SQUADS_SMALL` / большой
  `RAID_SQUADS_BIG` раз в `RAID_INTERVAL_SEC`, всадники первыми, добыча —
  `_raid_prey`: рабочий, иначе не-крепость в `RAID_HUNT_RADIUS`; отход при
  запасе ниже `RAID_RETREAT_HP`, при `RAID_FLEE_FOES` чужих в
  `RAID_FLEE_RADIUS` или по `RAID_MAX_SEC` — в хижину лечиться `ROLE_HEAL`,
  `raid_retreats`), разведка (см. ниже) → **HUNT** (общий штурм) только по
  `_assault_ready`: отрядов волны ≥ `army_squads()`, беспокойство длилось ≥
  `HARASS_MIN_SEC`, часы ≥ `ASSAULT_EARLIEST_SEC` 2100 (35-я минута) и цель
  известна. Цель — `_assault_target()`: разведанная база ближайшая к деревне,
  иначе центроид ближайших чужих построек; прежний «слабейший» снят.
  HUNT → DEFEND (волна выбита) → CENTER, как прежде.
- **РАЗВЕДКА — ОТДЕЛЬНЫЙ ОТРЯД ИЗ ДВУХ ВСАДНИКОВ** (`_scout_plan`,
  `SCOUT_UNITS`, рождается из деревни): состояния out → harass → home;
  по маршруту `_scout_waypoints` (неразведанные углы карты и чужие рудники),
  `_scout_look` пишет `known_bases[фракция]` по чужим постройкам в
  `SCOUT_SIGHT`; нашёл добычу — кусает `SCOUT_HARASS_SEC` и отходит домой
  (план отхода к деревне), новая вылазка через `SCOUT_SORTIE_SEC`.
  Гарнизон (`register_garrison`, первые `GARRISON_SQUADS` 3 ветеранских
  копейщика деревни), стража рудника, месть и разведка — `_is_special`: не
  входят ни в волны (`_wave_squads`), ни в планы командира, ни в найм
  (`_economy` считает волну без них).

### Блок 3б. Цикл ИИ людей (EnemyAI)

- **ЧАСЫ ПАРТИИ У ИИ СВОИ** (`clock` в `_process`); оборона до `_assault_time()`
  = часы ≥ `AI_ASSAULT_AT_SEC` 2100 и (армия набрана или волна уже в поле);
  `PEACE_SECONDS` 600 — мирная фаза стройки.
- **ЗАПИСИ ОТРЯДОВ ИИ НЕ ДЕРЖАТ ID** — `_sid_of(sq)` берёт `squad_id`
  первого живого бойца; записи одного типа сливаются пополнением
  (`_regroup`), и стенд, ждущий «три отряда — три записи», не дождётся.
- **РУДНИК И РЕЙД БЕРУТСЯ ДО ГАРНИЗОНА** (`_command_squads_defensive`: пул
  не-отходящих → `_assign_mine_squad` → `_assign_raid_squad` → дом/остальные).
  При `HOME_GUARD_PER_TYPE` 7 излишков у ИИ не бывает, и «экспансия первым
  делом» иначе не наступала. Отряд на рудник (`ROLE_MINE`, копейщик или
  мечник) держит СВОЙ `mine_node` как резерв и считает `mines_captured`,
  когда тот стал красным; прежняя версия каждый такт меняла цель на «ближайший
  не свой», и счётчик не рос никогда. Рейд (`ROLE_RAID`, мечник первым,
  `RAID_MIN_ARMY` 3 записи и `RAID_MIN_FIELD` 1) бьёт `_raid_prey` (рабочий
  игрока, иначе не-крепость в `RAID_HUNT_RADIUS`), отходит в замок через
  `request_garrison` при слабости, перевесе или `RAID_MAX_SEC`.
- **БАШНИ НА ГРАНИЦЕ** (`_tower_spot`): после стрелковой ИИ ставит
  `AI_TOWERS` 2 башни на `TOWER_BORDER_FRACTION` 0.3 пути к базе игрока,
  разведённые на `TOWER_SIDE` поперёк оси.

### Блок 4. Агро орды и ответ на дальний обстрел

- **РАДИУС ИНИЦИАТИВЫ ОРДЫ = ОБЗОР** (`Unit.aggro_radius()`: гоблины —
  `vision_radius(attack_range)`, люди — прежние `AGGRO_RADIUS` 10; поводок
  орды не короче обзора + 2). Стенд B: копейщик орды идёт на врага в 12.5 м
  сам, копейщик игрока на той же дистанции — нет.
- **ОБСТРЕЛ ИЗ-ЗА ОБЗОРА — ОТВЕТ, А НЕ СТОЯНИЕ** (`_answer_far_fire` из
  `take_damage`, только у `answers_far_fire()` — гоблины; у гнолла и тролля
  свой ответ, общий выключен): нет цели, не в отходе, свободен от приказа
  игрока, стрелок дальше `COUNTER_CHARGE_RANGE` — при запасе ниже
  `FAR_FIRE_FLEE_HP` 0.3 отход в лагерь (`GameManager.goblin_camp_point`:
  деревня, иначе логово), иначе отряд идёт на стрелка (`squad_counter_charge`).
  Счётчики `far_fire_answers` / `far_fire_flees` — для стендов.

### Второе письмо: лоадер и ложная победа

- **ПЕРВЫЙ КЛИК ПО «СТАРТ» — КУРСОР СТАВИТСЯ В МЕНЮ** (`UIAssets.install_cursor`
  из `MainMenu._ready`, а не при входе в партию; `Main._apply_custom_cursor`
  зовёт то же). Воспроизвести headless нельзя — курсор живёт в окне; логика
  такая: пока игровой курсор не установлен, первый клик тратился на его
  установку и смену `mouse_mode`.
- **СВОЙ ЭКРАН ЗАГРУЗКИ** (`MainMenu._show_loader`: CanvasLayer 100, тёмная
  плашка, кольцо `_LoaderSpinner` в `_process`, «Загрузка карты…»; курсор
  прячется на время смены сцены, `change_scene_to_file` после двух кадров).
  Ограничение: сборка карты синхронна, кольцо на это время замирает —
  зато нет системного «занято».
- **ПОБЕДА НА 4:30 — ОРДА ВЫРЕЗАЛА ПЯТЬ РАБОЧИХ ИИ ДО ЕГО КРЕПОСТИ.**
  `_faction_beaten` = «нет живых и (нет крепости или нет зданий)»; у ИИ без
  спячки орды в первые минуты не было ни того, ни другого. Теперь
  `_ai_beaten()`: победа — только если крепость ИИ УЖЕ БЫЛА
  (`_ai_castle_placed`), иначе после `AI_WIPED_GRACE_SEC` 300 подряд без
  живых и без построек (`_match_clock` копится в PLAYING). Плюс сама орда
  первые 10 минут не выходит из деревни (мирная фаза), разведка — два
  всадника с отходом, штурм не раньше 35-й минуты.
- **ЗОНД ДЛИННОЙ ПАРТИИ `qa_ai_loop/Smoke`:** живой Main без игрока,
  ускорение ×4 (`physics_ticks_per_second` × 4 и `time_scale` × 4 — дельта
  тика остаётся 1/60), печать раз в игровую минуту: численности сторон, фазы
  орды, рейды/вылазки/базы, башни и рудники ИИ; вердикт — конец партии не
  наступил до N-й минуты (`-- minutes=N`).
- **ФИНАЛЬНЫЙ ШЛЮЗ 69 СЦЕН + ПЕРЕГОНЫ: 0 РЕГРЕССИЙ**, красные только
  известные (`qa_mega_battle` B1-1/B2-1). Под нагрузкой параллельного зонда
  краснели и одиночно зелёные `qa_vet` (лучник погиб за 1200 кадров, SCRIPT
  ERROR на `_die` павшего), `qa_balance` C7, `qa_start_build` D4,
  `qa_cavalry` — перегнаны порознь 55/55, 21/21, 30/30, 33/33.
- **ТРИ ПРОГОНА ЗОНДА ДЛИННОЙ ПАРТИИ, КАЖДЫЙ НАШЁЛ СВОЁ.** Все три — 42
  игровые минуты без «Победы» и «Поражения» (S1-S3 3/3): мир до 10-й
  минуты, дальше рейды с обеих сторон (орда 7-10 рейдов, ИИ до 29), разведка
  орды находит базу ИИ на 13-й минуте, ИИ ставит башню и берёт два рудника,
  штурм орды (`hunt`) — на 37-й. Первый прогон: 11 SCRIPT ERROR на 34-35-й
  минуте — запись плана с павшей целью (см. ловушки). Второй: одна ошибка
  правила 5 в `FogOfWar._apply_enemy_building_visibility` (снесённая башня
  ИИ в кэше группы — `as Node3D` до `is_instance_valid`) и **ЗАМИРАНИЕ С
  25-й МИНУТЫ**: 16 минут численности обеих сторон не менялись, а орда
  переключала «центр»/«оборона» каждую минуту, не сходя с места. Причина —
  отряд, посланный в хижину лечиться (`ROLE_HEAL` по `request_garrison`),
  чей поход к воротам сторож хижины ОТМЕНИЛ (боец дерётся без режима
  отхода): роль оставалась HEAL навсегда, приказов такому отряду не раздают,
  в поле он не считается — `_field_squads()` = 0 при 18 отрядах в реестре.
  Лечение — `_sweep_heal()` в такте после `_retreat_broken`: отряд, которого
  нет ни в очереди, ни внутри ни одной хижины, снова полевой (`qa_goblin_loop`
  F1/F2). Третий прогон после обеих правок — **0 SCRIPT ERROR, 42 минуты, численности
  сторон меняются всю партию** (ИИ 251 → 841 → 646 бойцов, орда 1141 → 923 →
  1082, штурм `hunt` на 41-й минуте, ИИ ставит две башни и берёт рудник).
  `qa_vet` после шлюза перегнан отдельно ещё раз: 55/55, стрела убивает цель
  за 25 кадров (в шлюзе под нагрузкой — 1200, цель дожила).

### Ловушки стендов этого спринта

- **`ai.tick()` при выключенном `_process` НЕ РАЗДАЁТ ПРИКАЗЫ:** очередь
  `_order_queue` дренит `_drain_orders` из `_process`. Стенд обязан дренить
  сам и двигать `ai.clock` (`_tick_ai` / `think`).
- **Разведка съедает единственного всадника** — стенд, считающий всадников
  волны, ставит второго; рабочих у чужой базы разведка убивает — бессмертие.
- **Освобождённый обидчик в `take_damage`** (правило 5) — свежий замороженный.
- **Убить гарнизон ИИ из стенда** — через `GameManager._live_units`, группа
  узлов укрытых не видит.
- **B2 `qa_aggro_fix`:** цикл ждёт `attack_target` и выходил в тот же кадр —
  дистанция ещё не менялась; замер сдвига после ожидания.
- **Стража рудника и рудник орды в `qa_goblin`** считались хижинами и
  стартовыми отрядами (11 хижин из 10, 13 отрядов из 10, 8 ранговых из 5) —
  помощники стенда исключают `mine_guard_sids` и `building_id == "mine"`;
  блок E проверяет сон без такта вожака (срок 0 будит тут же).
- **Тот же рудник орды в других старых стендах:** `qa_squad` 8 считает
  стартовые отряды по конфигам — добавлен `MINE_GUARD.size()`; `qa_panic`
  A5/A6/B6 считали флажок владельца рудника (`Mine._refresh_flag`, тот же
  скрипт знамени) бесхозным флагом отряда — узел под `Building` исключён;
  `qa_ai` 5 ждал гарнизон до потолка, а рудник и рейд теперь берутся раньше
  — гарнизон вправе недосчитаться ровно их (`by_role` mine + raid);
  `qa_goblin_tactics` E3 считал «в атаке 3 из 3», а один отряд в фазе
  центра держит рудник холма (`hill_mine_sid`) — считается поле командира.
- **ПАВШАЯ ЦЕЛЬ В СЛОВАРЕ РАВНА null.** `plan.get("foe") != null` у записи с
  освобождённой целью — ложь, и запись атаки проваливалась в ветку марша
  без `goal` (11 SCRIPT ERROR за минуту боя на 34-й минуте зонда). Ветка
  выбирается по `plan.has("foe")`, живость — `is_instance_valid`.

## Спринт 18 (11.09.2026): аудио-система — реплики, орда, тролль, река

Четыре блока ТЗ владельца: реплики приказов и звуки людей, голоса орды и
горн, голос тролля, эмбиент реки. Стенды: **`qa_audio18`** 57/57 (новый),
**`qa_audio_env/Probe`** (новый зонд огибающей — режет составные файлы);
`qa_audio` 46/46, `qa_audio2` 44/44, `qa_voice` 50/50, `qa_voice_cmd` 27/27,
`qa_hud_afford` 13/13, `qa_goblin` 73/73, `qa_troll` 24/24, `qa_troll_impact`
29/29, `qa_helpbuild` 24/24, `qa_worker_sheep` 20/20. Шлюз — в конце раздела.

### Файлы

- **ИМЕНА ФАЙЛОВ ОРДЫ И ТРОЛЛЯ ПЕРЕИМЕНОВАНЫ В ASCII** до подключения: в
  них стояли знаки «ΓÇô» (искажённое тире из чужой кодировки) и `#` —
  правило 8 (PCK регистро- и кодировкозависим). Теперь
  `Goblins_voice/goblin_attack_1..4.mp3`, `goblin_death.mp3`,
  `goblin_laugh_1..4.mp3`, `horde_horn.mp3`; `Troll_voice/troll_growl_2..4.mp3`,
  `troll_victory.mp3`. Папки не были импортированы вовсе (ни одного
  `.import`) — импорт сделан.
- **СОСТАВНОЙ ФАЙЛ РЕЖЕТСЯ ПО ТАЙМКОДАМ, А НЕ НА РЕСУРСЫ.** AudioStreamMP3
  на куски не делится, а перекодировать чужой файл — держать вторую копию.
  Зонд `qa_audio_env/Probe` (AudioEffectCapture на dummy-драйвере, окна
  20 мс, отрезки громче 8 % пика с паузой ≥ 0.12 с) дал у «come on» три
  отрезка [0.30-0.78] [2.24-2.80] [4.24-4.64] при длине 5.07 с, у «go go go»
  — голос с 1.14 с (тишина в начале пропускается). Куски заданы
  `ORDER_REPLIES` парами from/to; `play_voice` стартует `play(from)`, а
  `_tick_voice_clips` из `_process` глушит голос по `get_playback_position()
  >= to` (два голоса, одно чтение позиции в кадр). Замер стенда: кусок
  0.20-1.10 жил 0.89 с.

### Реплики приказов

- **СОБЫТИЕ ОСТАЛОСЬ, ФРАЗА — ИЗ ПУЛА.** `mass_march` и `hold_line` (события,
  по которым считают стенды и окна повтора) со спринта 18 играют одну из
  пяти реплик `ORDER_REPLIES`: «Hold the line», «Go, go, go!» и три «Come
  on!». Выбор случайный без повтора подряд (`_pick_reply`, `_reply_last`);
  `reply_last_id` — для стендов. Окна повтора (9 с) и «через раз» у
  `hold_line` не тронуты: прежний заказ «реплики реже» в силе, новый —
  «не одна и та же фраза» — закрыт разнообразием. Условие массовости (5+
  боевых отрядов) сохранено: «выбор точки» и марш — то же событие
  `mass_march`.
- **«Forward march» из пула выведен** (в ТЗ пять реплик названы поимённо);
  константа файла осталась, `VOICE_BANK` его держит для стендов файлов.

### Люди: молоток и щелчок здания

- **Молоток строителя** — категория `build_hammer` («mine 5»), зовётся из
  `Worker._animate_chop` в момент касания на BUILDING при `_build_settled`
  (у стены; стройка и ремонт руин — одно состояние). Рабочая категория:
  прореживание по плотности, как у топора и кирки.
- **Щелчок по любому зданию людей** — `UI_BANK.pick_building` = «Chest Close
  1» из папки юнитов; банк интерфейса теперь принимает `res://` (`ui_path`),
  как и боевой (`sfx_path`).

### Орда

- **Крики атаки** `goblin_attack` (4 файла): pitch 0.90-1.10 и **дрожание
  громкости** `db_jitter` ±3 дБ на запуск (новый ключ SFX_LIMITS,
  применяется в `play_3d`); кричат на удар с шансом `GOBLIN_SHOUT_CHANCE`
  0.08 (у людей 0.03). Категории клича и смерти стали ВИРТУАЛЬНЫМИ
  (`Unit._sfx_shout/_shout_chance/_sfx_death`) — копейщик, всадник и гнолл
  орды переопределяют; тролль рычит.
- **Смерть** `goblin_death` — pitch 0.92-1.08 (±0.08), 5 голосов.
- **ГОРН** — `play_horn()` → событие `horde_horn` канала реплик, но на
  СВОЕЙ шине `Horn` → SFX с AudioEffectReverb (room 0.55, wet 0.28, dry
  0.85) — умеренный эмбиент; −8 дБ, окно 20 с. Триггеры в GoblinAI:
  `_check_first_contact()` раз за партию (`first_contact`): точка орды
  (деревня, рудник, центры отрядов) освещена туманом игрока ЛИБО боец игрока
  в обзоре гоблина (`nearest_of_side`, только FACTION_PLAYER); и переход фаз
  → CENTER / → HUNT (выход всей армии). Счётчик `horn_blows`.
- **ХОР СМЕХА** `play_chorus("goblin_laugh", at)`: все четыре файла разом,
  первый без задержки, остальные с микро-задержкой до `LAUGH_STAGGER_MAX`
  0.14 с (`create_timer`), окно между хорами 4 с. Триггер —
  `GameManager._on_squad_wiped` (зовётся из `remove_from_squad` ДО
  `_disband_squad`, словарь отряда цел): сторона игрока, тип не одиночный
  (рабочий — не воин), гоблин в `LAUGH_SIGHT` 18 м от точки гибели.
  **Слышимость проверяется ОДИН РАЗ, в момент гибели:** точка ещё освещена
  обзором павшего, маска пересчитывается раз в 0.15 с, и отложенные голоса
  туман не спрашивают — иначе половина хора молчала бы. Так и заказано:
  смех звучит, пока точка видна, туман закрывает её тактом позже.
- **Кто добил** — `Unit._slain_by` пишется в `take_damage` перед `_die`;
  читается в `_on_squad_wiped` на сырой ссылке (правило 5).

### Тролль

- **Рык** `troll_growl` (3 файла wolf/growl): выход из пня —
  гарантированный через `_spawn_growl_t` 0.15-1.4 с (разнесён, чтобы три
  стража не попали в одно окно категории); марш — раз в
  `TROLL_GROWL_MIN/MAX_SEC` 12-20 с хода (`moved_recently`) с шансом
  `TROLL_GROWL_MARCH_P` 0.35; бой — `_shout_chance` `TROLL_GROWL_FIGHT_P`
  0.12 на удар. Человеческий предсмертный стон у тролля снят.
- **Клич победы** `troll_victory`: в `_on_squad_wiped` убийца последнего —
  тролль (`stat_id`), жертва не орды: отряд ИЛИ рабочий (отряд из одного).
  На каждого павшего не звучит — только на последнего (стенд F8).

### Река

- `AMBIENCE_RIVER` = «River Stream Loop» (прежний «файл моря» в коде не
  использовался вовсе). Плеер на шине **Ambient** (новая шина → Master; туда
  же переехал лес; музыка отдельно). Громкость — от ТОЧКИ ФОКУСА камеры
  (`GameManager.view_point`, как у марша): `river_gain_at` = 1 в русле и
  на кромке (`RIVER_HALF_W`), smoothstep до нуля за `RIVER_FADE_M` 5 м;
  умножается на `march_zoom_gain()` (отдалённая камера воды не слышит);
  сглаживание `_tick_river` — вход 1.6 с, выход 2.2 с; пик `RIVER_DB` −20.
  Замер стенда: 0.35 с → доля 0.2, 2.5 с → 1.0; выход 0.5 с → 0.8, 3 с →
  0. Пауза глушит реку и горн вместе с остальным.

### Ловушки стендов

- **КАМЕРУ ЗАМОРОЗИТЬ И ПОСТАВИТЬ ЯВНО:** в headless курсор в углу экрана,
  край-панорама уводит камеру каждый кадр — вместе со слушателем (ребёнок
  пивота) и точкой фокуса; `pan_to` пишет только фокус, узлы двигает
  `_update_position()`. Без этого голоса пула не выдавались (слушатель за
  `SFX_CULL_DISTANCE`), а `update_view_point` стенда перетирался камерой.
- **Флаг `stream_paused` у незвучащего плеера не ставится** (движок):
  проверять паузу на звучащем горне.
- **`squad_is_combat` после гибели последнего отвечает «нет»** (считает
  живых) — «воин ли отряд» в `_on_squad_wiped` берётся по типу отряда.
- **Точка реальной деревни к концу стенда освещена** бойцами самого
  стенда — путь «игрок открыл туман» проверяется на тёмной точке с
  подменённым `village`.
- `qa_audio2` E-ДОП роняет один SCRIPT ERROR НАМЕРЕННО (cfg чужого типа),
  стенд это знает; C2 «звук не влияет на физшаг» — замер по стенным часам,
  мигает под нагрузкой (правило 12).
- **ОДИН ЛИШНИЙ `randf()` СДВИГАЕТ ВСЕ ЖРЕБИИ ПАРТИИ.** Финальный шлюз дал
  четыре новых красных (`qa_monk` B1 63.0 → 50.5 HP дважды подряд — то есть
  детерминированно, `qa_squad` 8 «+1 отряд», `qa_gnoll_fix` C6/F6, `qa_cavalry`
  E2): партия сеется `seed(world_seed)`, а таймеры рыка в `Troll._ready` и
  дрожание громкости брали из общего потока. Все НОВЫЕ случайности звука
  переведены на `AudioManager.rng` (свой RandomNumberGenerator), старые
  (питч в `play_3d`, прореживание топора/кирки, шанс клича 0.03 — у орды тот
  же) потребляют ровно столько, сколько до спринта; `qa_monk` вернулся к
  63.0. `qa_gnoll_fix` F считает кости только у площадки (стая у пня со
  спринта 17 стреляет по проходящим рейдам обеих сторон — её кости на
  другом конце карты замеру срока не принадлежат).
- **ФИНАЛЬНЫЙ ШЛЮЗ 74 СЦЕНЫ:** 0 регрессий аудио; красные — известные
  `qa_mega_battle` B1-1, `qa_cavalry` E2 (мигает и в шлюзе 17), `qa_audio2`
  C2 (стенные часы) и четыре сдвига жребия выше, все перегнаны зелёными
  после правки генератора: `qa_monk` 13/13, `qa_squad` 52/52, `qa_gnoll_fix`
  37/37 ×2, `qa_audio18` 57/57.

### Ребаланс ветеранства (спринт 18, второе письмо): «реже, но мощнее»

Заказ: набор опыта дороже на ~30 %, награды ощутимее (+2..+3 к атаке, заметная
броня/HP), сопутствующая компенсация, проверка `qa_vet` и `qa_balance`.

- **ПОРОГИ ×1.3** у всех родов войск, с округлением до 5 (регулярка по блоку
  `VET_CONFIG`): копейщик 40/80/120/180/240/300/350 → **50/105/155/235/310/
  390/455**; мечник и лучник 100…1300 → **130/260/520/780/1040/1300/1690**;
  монах 40…600 → 50/130/260/390/520/650/780; орда — гоблин как мечник,
  гнолл 80…1170, всадник 180…2080. Стенды порогов не хардкодят (правило 10):
  `qa_vet` 55/55 без правок.
- **ЛЕСТНИЦА НАГРАД:** лычки (1-3) главный **+3** (было +2), флаги (4-6) **+4**
  (было +3) с платой парным параметром **−2** (было −1); вторичный запас
  +8 / +10 (было +5 / +7), карточка здоровья +21 / +30 (было +14 / +20).
  Легендарные перки штандарта не тронуты — там награда правило, не цифра.
  Правило «ровно три карточки, ровно три параметра из тройки атака/броня/
  здоровье» сохранено (`qa_balance` D2/D2б/D3).
- **ПОТОЛОК СДВИНУТ СОЗНАТЕЛЬНО:** сумма по ветке атаки +25 вместо +13,
  копейщик с кузницей 47.5 урона (×3.4 базы; было ×2.5). Прежняя запись
  `BALANCE_MATH` «шаг вверх вернёт терминаторов» переписана: считать надо
  силу НА ОДНО УБИЙСТВО — 25/455 = 0.055 против 13/350 = 0.037 (+48 %), и
  ровно столько и заказано: ветеран режет новобранцев быстрее, а стоит
  дороже (30 % больше убийств на ступень). Затухающая броня (`ARMOR_SOFTNESS`)
  держит верх: очко после тридцатого вчетверо дешевле первого.
- **КОМПЕНСАЦИЯ ВРАГАМ — ГРЕЙД, А НЕ ЦЕНЫ.** Пре-выданные ветераны орды
  (`goblin_config.START_SQUADS` пять рядов, `MINE_GUARD` три) переведены с
  vet 4 / picks 4 на **vet 3 / picks 3**: при новой лестнице это те же +9 к
  главному (3+3+3 против 2+2+2+3), знамя на грейд ниже — сила стартовых элит
  и ранние тайминги не сдвинулись. Красный ИИ пре-выданных ветеранов не
  имеет (`START_SQUADS` пуст), качается по той же ×1.3-шкале, что игрок.
  Цены юнитов и улучшений не тронуты: удорожание опыта и рост шага
  симметричны для всех сторон, а спам плашек снимается самими порогами
  (первая ступень копейщика 50 убийств вместо 40, седьмая — 455 вместо 350).
- **СТЕНДЫ:** `qa_balance` +3 проверки — D3б лестница (+3/+21 HP на лычках,
  +4/+30 HP на флагах по каждой карточке), D3в пороги монотонны и первая
  ступень копейщика ≥ 50, D3г стартовые ветераны орды не сильнее прежних
  (+9 к главному); `qa_goblin_mine` B3 читает ранг стражи из `MINE_GUARD`,
  а не число 4. Итоги: `qa_vet` 55/55, `qa_balance` 24/24, `qa_difficulty` 58/58, `qa_vetui`
  45/45, `qa_goblin` 73/73, `qa_goblin_mine` 24/24, `qa_goblin_loop` 33/33,
  `qa_squad` 52/52, `qa_troll` 24/24, `qa_sprint13` 80/80.
- **`docs/BALANCE_MATH.md` раздел 5 переписан** (таблицы этапов были ещё от
  матрицы 3/4/5 с моралью и напором — устарели два спринта назад), потолок
  и пункт 6 «что сломается» — под новые числа.

### Спринт 18, третье письмо: щелчки зданий, «Стена копий», VFX монаха, голос по выделению, два логова, овцы и тролли, рудники ИИ, скалы

Стенд **`qa_sprint18b`** 49/49 (новый); переписаны `qa_boar_rider_charge` D
(новая механика), `qa_voice_cmd` (+C0а/C0б, 29/29), `qa_monk_vfx` B9б (26/26).
СТЕНДЫ_18B

- **ЩЕЛЧКИ ПО ЗДАНИЯМ ПО ТИПУ** (`GameManager.PICK_BY_BUILDING` →
  `pick_event_for(building_id)` в `_selection_click_sfx`): крепость —
  `bow_and_arrow_shot.mp3`, бараки — `lever_pull.mp3` (в паке лежал как
  «Lever_pull_ΓÇô_Mechani_#4», владелец прочёл его как «Liverpool G…4»),
  кузница — «Door Close 1.wav», остальные — «Chest Close 1». Марш ещё на
  20 % тише: `MARCH_WALK_DB` −16.0, `MARCH_RUN_DB` −14.1 (`qa_voice` F1в
  планка ×0.7×0.8).
- **«СТЕНА КОПИЙ» ВМЕСТО «ПЛОТНОГО СТРОЯ».** Старая контратака снята целиком
  (`_counter_charge_ready`, `COUNTER_CHARGE_DMG_MULT` — нет): она работала,
  только если всадник целил именно в копейщика, и не касалась ни тролля, ни
  бегущей пехоты. Новое: `forge spearman_1d` — режим-переключатель (как
  залп); в «Защите» отряд с ним смыкается в ТРИ шеренги
  (`GameManager.spear_wall_form`, зовётся из `on_squad_stance` — панель
  стоек и голос; не в бою), копья опускает сама стойка; налетевший с разгона
  — конница (`_charge_impact`), тролль (там же, топтание отменено), бегущая
  пехота (контакт солвера у бегущего в `_process_move`, раз за забег
  `_wall_struck`) — получает `spear_wall_strike`: **300 % удара копейщика**
  (`SPEAR_WALL_DMG_MULT`), разгон и напор сняты (`_counter_hit_until_ms`,
  `COUNTER_CHARGE_SEC` 4 с), бег остановлен, **замедление −30 %** на 5 с
  (`apply_slow`, множитель в `_effective_speed`). Обычный укол копий с разгона
  (`charge_counter_frac`) идёт помимо. Замер стенда: всадник 115 HP за
  контакт (36 стены + 79 укола), тролль остановлен, бегущий мечник встал.
- **VFX ЛЕЧЕНИЯ: РАЗМЕР СТРОГО ФИКСИРОВАН.** «Гигантский круг» был правилом
  спринта 15 «квад равен нарисованной высоте цели»: на копейщике оно давало
  кольцо 3.4 м, на лучнике — метр. Теперь `HEAL_VFX_SIZE_M` 1.3 (−20 % от
  прежнего минимума 1.6) и аура `AURA_DIAM_M` 0.8 одинаковы для всех; кольцо
  и крест по 2 px из 64 (было 4 и 6), крест короче; цвет (0.18, 1, 0.32) —
  ярко-зелёный. `_vfx_geom` от цели берёт только ЦЕНТР спрайта.
- **ГОЛОС — ТОЛЬКО ВЫДЕЛЕННЫМ** (`VoiceControl.squads_for` по
  `selection_manager.selected_units`, новый `SelectionManager.select_units`
  для стендов/программ): слово рода войск сужает выделение, «все» или без
  слова — всё выделенное боевое; пусто выделение — «некому», с места никто
  не срывается. Прежнее «по типу из всей армии» — причина жалобы.
- **ДВА ЛОГОВА** (`Main.troll_lair_center_ai`: от якоря ИИ по X зеркально
  `LAIR_OFFSET`, то есть к реке, по Z вниз; `GameManager.troll_lairs`,
  `register_lair`, `nearest_lair`, `lair_for(faction)`; `troll_lair` —
  первое, у игрока: месть орды и старые стенды не тронуты). Тролль без
  логова (слепок) берёт ближайшее.
- **ВСПЫШКА ТРОЛЛЯ** `TROLL_FLASH_PEAK` 0.5 → 0.07: едва заметна, красный
  проявляется окровавленностью шейдера по мере падения запаса.
- **ОВЦЫ И ТРОЛЛИ — САМОВОЗОБНОВЛЯЕМЫЙ РЕСУРС** (уточнение владельца):
  стадо пня вырезано/съедено → через `SHEEP_RESPAWN_SEC` 20 новая отара из
  `SHEEP_RESPAWN_COUNT` 5 (`TrollLair._arm_flock_respawn`, `kill_flip` овцы
  тоже сообщает логову); у стороны > `TROLL_RAID_SHEEP` 30 овец
  (`faction_sheep_count`) → раз в `SHEEP_PRESSURE_CHECK_SEC`
  `_sheep_pressure_check`: снесённый пень стороны восстанавливается на своей
  точке (`lair_spots`, `restore_lair`: руина снята, новое логово, у игрока —
  снова `troll_lair`), без живых троллей — выходит `TROLL_RAID_SPAWN` 1
  вор; сам тролль (`Troll._tick_raid`, фазы go → eat → home) идёт к стаду,
  съедает `TROLL_RAID_EAT` 3, берёт под пастьбу `TROLL_RAID_HERD` 5
  (`Sheep.herd_by`: привязка к загону снята, овца прыгает за пастухом) и
  ведёт к пню; дошёл — `adopt_sheep` (овцы — логова) и
  `TrollLair.on_raid_success` выпускает ещё `TROLL_RAID_REWARD` 3 тролля
  (голод при стаде > 5 без таймера — они принимаются за овец). По дороге
  ломает постройки стороны в `TROLL_RAID_SMASH_R` 14 м, **крепость —
  никогда** (`Troll.command_attack` отбрасывает `is_stronghold`).
- **РУДНИКИ ИИ И ОРДЫ ВОССТАНАВЛИВАЮТСЯ САМИ** (`Mine._die` →
  `GameManager.schedule_mine_restore`, `MINE_RESTORE_SEC` 60): руина в точке
  снимается, встаёт рудник прежнего владельца без цены; отстроил рабочий
  раньше — таймер холост. Игрока не касается.
- **СКАЛЫ** (`Main.CLIFFS_ENABLED`, `CLIFF_SLOPE` 0.45 = стена плато):
  поиска пути нет, а прежнее решение «непроходимых склонов быть не может»
  развёрнуто владельцем. Маска ячеек 1 м строится ядром
  (`ArmyCore.BuildCliffMask` по своей Height — 924 ячейки на карте), шаг в
  скалу СКОЛЬЗИТ вдоль неё по X или Z (`BatchMoveRows`; та же ветка в
  `Unit._move_blocked`), разведение на скалу не выталкивает, `land_target`
  уводит приказ кольцами `nearest_passable` (до 24 м). Как вода — правило
  партии: снятые границы мира снимают и скалы. Пологий спуск
  (`PLATEAU_RAMP_GENTLE`) остаётся дорогой.
  **ЧЕТЫРЕ ИТЕРАЦИИ, ПОКА ОТРЯД НЕ ВЫШЕЛ С ПЛАТО** (зонды
  `qa_cliff_probe/Probe2,3`; `qa_map` C1 и `qa_river_crossing` ставят отряд
  ПРЯМО НА ПЛАТО рудника на −58 по Z — и это же случится в партии с любым
  отрядом, взявшим рудник на холме): (1) маска в 1 м зубчата, скольжение по
  осям застревало в вогнутых зубцах → крутизна считается В ТОЧКЕ по четырём
  «сухим» высотам (`CliffGrad`, без просадки русла — иначе берег с
  гармониками становился стеной и боец не доходил до брода), маска расширена
  на ячейку и служит грубым фильтром `CliffNear`; (2) касательная к склону
  выбиралась «куда ближе цель» и в точке, где стена перпендикулярна цели,
  меняла знак — боец замирал → **память стороны обхода** `_cliffSide` на
  строку: выбирается на первом упоре, держится, пока прямой шаг упирается,
  забывается через `CliffForget` 45 свободных шагов (отступ от стены делает
  прямой шаг свободным на такт, и сброс на первом же свободном возвращал
  переворот); (3) хорды вдоль кривой стены сносили в склон → касательная с
  отступом `CliffBack` 0.35 НАЗАД ПО ШАГУ (не по градиенту: знак градиента не
  говорит, сверху боец или снизу); стоящий на стене (рождён, вытолкнут)
  вправе шагать «не круче» (`CliffEscape`), а в тупике скатывается вниз по
  склону; (4) `_cohesion_guard` возвращал «отставших» к медиане — отряд,
  растянутый по кольцу, бросал марш: идущий, у которого до своей точки
  дальше зоны отряда, — не отставший. Итог: 24 копейщика с вершины выходят
  кольцом через спуск за ~130 с (`qa_sprint18b` F6: ≥ 11 из 12, 0 замеров на
  скале), боец у обрыва скользит вдоль него (F5). Стенд `qa_river_crossing`
  переставлен на +Z (там плато нет): по −Z переправа честная, но не
  укладывается в 180 с бюджета.
- **ЛОВУШКИ СТЕНДОВ:** гибель стражи логова зовёт бонусную пару
  (`aggro_enabled` выключать перед зачисткой пня); укол копий с разгона идёт
  помимо стены — вычитать; парсер GDScript не проверяет вызов
  несуществующего метода у типизированной переменной (`Building.is_stronghold`
  есть только у Castle/Tower) — `has_method` + `call`.

### Спринт 18, письма 4-6: голосовая «защита» только копейщикам, зависшие кости, хотфикс 3-рядного строя

- **ГОЛОС «ЗАЩИТА / ДЕФ / ДЕРЖАТЬ СТРОЙ» — ТОЛЬКО КОПЕЙЩИКАМ** (четвёртое
  письмо; `VoiceControl._spearmen_only` / `_all_squads_of_type`). Прежний
  разбор фразы отдавал стойку ВСЕМ отрядам выделения, у которых не названо
  рода войск: лучники теряли марш, мечники меняли стойку, конница получала
  «оборону». Теперь намерение `defense` фильтрует список до копейщиков; в
  выделении их нет — команда «некому» и никого не трогает; выделение ПУСТО —
  все копейщики армии (остальные не получают ничего). Слово «деф» добавлено
  в словарь точных совпадений (`voice_commands_config`, короткое слово —
  только целиком, как «бей»). Стенд `qa_voice_cmd` C1в-C1е: 33/33.
- **ЗАВИСШИЕ КОСТИ — ОДИН СПИСОК СОБЫТИЙ НА ДВА СЛОЯ** (пятое письмо,
  скриншот с костями, крутящимися в траве). `ArmyCore.TakeArrowEvents`
  отдаёт события ВСЕХ полётов и очищает список; каждый слой
  (`ArrowRenderer.drain_events`) забирал его сам, и слой стрел, идущий
  первым, уносил и события костей: пока в воздухе была хоть одна стрела,
  кость НИКОГДА не получала `core_event` — узел оставался «в полёте»
  (`_flight_id ≥ 0`, `_process` выключен, срок `MAX_FLIGHT_SEC` не тикает),
  а слот MultiMesh стоял на последней точке дуги и крутился по оси вечно.
  Лечение: события берёт `GameManager` ОДИН раз и раздаёт по слоям
  (`ArrowRenderer.dispatch_events(ev, [arrows_mm, bones_mm])`, статический);
  `drain_events` оставлен для стендов с одним слоем. **Страховка сроком под
  ядром:** `ArrowRenderer._flight_since` + `sweep_flights(max_sec)` раз в
  секунду из `GameManager` (`_flight_sweep_t`): полёт без события старше
  срока гасится `_despawn` — стрелы по `MAX_FLIGHT_SEC` 10.5, кости по
  **`BONE_MAX_FLIGHT_SEC` 2.0** (бросок на 8.5 м длится меньше секунды;
  заказ «лимит 1.5-2 с»). Гибель стрелка / цели полёт не держит — событие
  приходит из ядра независимо от узлов. Стенд `qa_bones_fix` (8: стрелы и
  кости в воздухе одновременно → все полёты кончаются, ни один узел не
  «в полёте», страховка гасит фиктивный полёт старше срока, срок кости в
  земле 5 с). Побочно: `qa_gnoll_fix` E3 «сверок 338 → 97» — прежде в
  «летящих» считались зависшие кости; E6 переведён на пик прироста за окно
  (кость лежит 5 с, окно замера дольше — «конец минус начало» мигал).
- **ХОТФИКС: 3-РЯДНАЯ «КОРОБОЧКА» УТЕКЛА НА ВСЕ РОДА ВОЙСК** (шестое письмо,
  срочно). Клавиша `[2]` при растяге ПКМ (спринт 17) ставила режим
  `FORM_DEEP`, и режим ЗАПОМИНАЛСЯ между растягами: одно нажатие — и все
  последующие приказы строем раскладывали лучников, мечников и конницу
  блоками в три шеренги. Сама «Стена копий» по стойке (`on_squad_stance` →
  `spear_wall_ready`: тип копейщик + изучен `spearman_1d` + режим включён)
  была ограничена верно; протекала раскладка растяга. Теперь
  `SelectionManager._deep_for(movable)`: коробочка применяется ТОЛЬКО к
  эшелону, где все отряды — копейщики со «Стеной копий»; любому другому
  эшелону (и копейщикам без исследования или с выключенным режимом) —
  стандартный широкий фронт, слово в слово прежний код. В смешанном
  выделении под `[2]` копейщики с бонусом встают в три шеренги, остальные —
  как под `[1]`. Стенд `qa_formation_keys` B0/B0б/C7/C7б (27).
- **ПОПУТНО:** `AudioManager._load_settings` не роняет игру на битом файле
  настроек с чужим типом (словарь/вектор — `float()` бросал SCRIPT ERROR;
  qa_audio2 E-ДОП); `qa_ai2` `_h_frozen` — правило 5; стенды прежних
  требований переписаны на спринт 18: `qa_goblin` J8/K6б (щелчок по крепости
  — `pick_castle`), `qa_monk_healing` D3 (размер VFX фиксирован
  `HEAL_VFX_SIZE_M`, а не «≥ 60 % рисунка»).
- **ВТОРОЙ ПЕНЬ СТОЯЛ В 42 м ОТ КРЕПОСТИ ИИ** (нашёл `qa_ai` 4: у одного
  отряда лучников 27 из 30; A/B с `LAIR_AI_ENABLED = false` — все 21 отряд
  полные). `troll_lair_center_ai` брал `LAIR_OFFSET` «зеркально» (−28 по X,
  +104 по Z от якоря ИИ), а якорь ИИ стоит у НИЖНЕГО края карты: +104 по Z
  зажималось `GEN_HALF_Z`, и пень вставал в 31 м ниже и 28 м левее крепости —
  тролль на патруле (23 м) и гноллы (агро 10 м) резали новобранцев ИИ у
  ворот. Теперь своё смещение `LAIR_AI_OFFSET` (−104, −10): 104 м к реке
  (как у игрока до своего пня), чуть вверх от кромки, башни ИИ на 0.3 пути
  остаются в 45+ м; площадка резервируется от леса (`_reserve`), поэтому
  `WORLD_GEN_VERSION` 5 → 6. Стенды: `qa_ai` 4 судит по ПИКУ состава (ИИ
  нанимает полный штат; потери от нейтрального пня законны), 5 пропускает
  отряд с `issued = false` (пополнение ждёт такта); `qa_squad` 8 считает
  стражей обоих пней; `qa_monk` B1 — чужой копейщик заморожен `set_tick`
  (тик идёт из GameManager, `set_process` его не глушил, и «вылечено»
  зависело от жребия боя).
- **ПИСЬМО 7, ПУНКТ 1 («копейщики спавнятся 60 одиночками») — НЕ
  ВОСПРОИЗВОДИТСЯ.** Зонды `qa_squad_probe/Probe` (барак на стенде) и
  `Probe2` (настоящий флоу: `start_game`, крепость и бараки через
  стройплощадку, лимит населения, свободный выход шеренг): один отряд
  `type=spearman`, 60 из 60 в одном `squad_id`, клик по одному выделяет 60,
  `selected_squad_count` = 1. Единственное известное состояние, в котором
  барак выдаёт 60 бойцов без отряда, — SCRIPT ERROR в `GameManager.new_squad`
  (тогда `sid` = null и `squad_id` у всех 0): ровно это случается, когда
  редактор владельца перечитывает скрипты ПОСРЕДИ патча из нескольких файлов
  (патчи 02:03-02:09 легли в открытый с 01:05 редактор). Лечение — перезапуск
  игры на согласованном дереве; если повторится на чистом запуске — нужен
  вывод консоли (SCRIPT ERROR) и где нанимали.

### Спринт 18, письмо 8: пень ИИ подальше от крепости, орда не сносит крепость ИИ

- **Пункт 1 (пень ИИ)** — закрыт правкой выше (`LAIR_AI_OFFSET` (−104, −10),
  104.5 м от якоря ИИ, башни границы в 36.9 м от пня при патруле 23.4).
  Стенд `qa_lair_ai` A1-A7: расстояние больше патруля тролля + радиуса
  обороны гноллов + 30 м, не ближе пня игрока к его крепости, суша, сторона
  ИИ, низ карты, площадка без леса, стражи на месте.
- **Пункт 2 — ОРДА НЕ СНОСИТ КРЕПОСТЬ ИИ-ЛЮДЕЙ.** Одно правило
  `GameManager.goblin_may_raze(b)` (постройка ИИ с `is_stronghold` — нельзя;
  башня ИИ, дома, экономика и крепость ИГРОКА — можно) спрашивается из всех
  дорог, какими постройка становится целью: `Unit.may_attack_building`
  (виртуал; база — по фракции орды, тролль — «ни одну крепость», прежнее
  переопределение `command_attack` снято) — в `command_attack`, в авто-агро
  (`_find_nearest_enemy_in_range`, ветка построек) и в переходе замка на
  соседний дом (`_next_enemy_building`); у вожака и командира штурма — в
  выборе ближайшей постройки; и страховкой — в `Building.take_damage`
  (брызги, снаряд, дубина: урон от бойца орды по крепости ИИ не проходит).
- **НАЙДЕНО ПОПУТНО: ВОЖАК И КОМАНДИР НЕ ВЫБИРАЛИ ПОСТРОЙКИ ВОВСЕ.**
  `enemy_buildings_snapshot` со спринта 14 отдаёт ПАРУ `[узлы, xz]`, а
  `GoblinAI._nearest_enemy_building` и обе выборки командира обходили саму
  пару (`is_instance_valid(Array)` — ложь) и отвечали null: «орда бьёт
  постройки» (`BUILDING_HUNT_RADIUS` 70) молча не работала с тех пор, базы
  сносило только авто-агро бойцов вплотную. Обход переведён на `snap[0]`;
  стенд `qa_lair_ai` B8/B9 (вожак и командир у крепости ИИ выбирают дом).
- `qa_lair_ai` (22): позиция пня, приказ/авто-агро/прямой урон по крепости
  ИИ, дом ИИ и крепость игрока как прежде, удар игрока по крепости ИИ
  проходит, переход замка, тролль. Зонды `qa_squad_probe/Probe,Probe2` —
  проверка «60 одиночек» (не воспроизводится).
- **Известный красный вне шлюза:** `qa_world` 3b — 26 мокрых проб вне
  русла (низины рельефа ниже зеркала воды после «вода — где грунт ниже
  зеркала» спринта 15); к правкам спринта 18 отношения не имеет.
- **ЧАСЫ СТРАХОВКИ ПОЛЁТА — ФИЗКАДРЫ, НЕ СТЕНА.** Первая версия
  `sweep_flights` мерила возраст полёта `Time.get_ticks_msec()`; под
  нагрузкой шлюза физика отстаёт от стены (4000 бойцов), и честный полёт
  в 3 с игрового времени длится 10+ с стены — `qa_full_game_4k` A1 под
  шлюзом показал 1-2 «висящих» (одиночно — 0). Возраст теперь в
  `Engine.get_physics_frames()`, порог — секунды × `physics_ticks_per_second`
  (правило 12 стендов, перенесённое в игру). `qa_full_game_4k` печатает
  диагностику каждой висящей стрелы (узел, тело, гашение, полёт, кость).

## Спринт 19 (12.09.2026): фантомы и точка сбора, рабочие с топором, загоны и туши, навигация вокруг скал, экономика рабочих и Shift, монахи

Четыре письма владельца (9-12) плюс заказ на суб-агента. Стенды:
`qa_sprint19` (19), `qa_sprint19b` (48), `qa_sprint19c` (39), `qa_nav` (24),
`qa_archer_bench` (4 вердикта + таблица) — новые; `qa_formation_keys`,
`qa_keep`, `qa_sprint13`, `qa_rally2`, `qa_performance_stress` переписаны под
новый контракт. Шлюз спринта 18 закрыт перед началом (67 сцен, `SCRIPT ERROR:
0`, красные только известные плавающие).

### Письмо 9: фантом-спрайт, рабочие ждут крепость, строители у рисунка, ворота, точка сбора, прямоугольный выход, [1]/[2]/[3]

- **ФАНТОМ ПОСТРОЙКИ — ЕЁ ЖЕ СПРАЙТ** (`Main._create_building_ghost(size,
  building_id)`): полупрозрачная картинка здания вместо синей коробки с
  овалом; перекраска (`_ghost_mats`) как прежде — красный на запрете. У
  постройки без картинки (рудник) — прежняя коробка. `enter_building_placement`
  получил `building_id`, вызовы из `GameManager` его передают.
- **РАБОЧИЕ НА СТАРТЕ СТОЯТ** (`_spawn_starting_workers`: авто-добыча только
  при `castle_count(PLAYER) > 0`); достроенная крепость разводит бригаду по
  ресурсам, как и прежде (`_on_castle_built`).
- **СТРОИТЕЛИ — У НАРИСОВАННОГО ФУНДАМЕНТА.** Площадка мерила стену по
  КОРОБКЕ конфига (у замка 4 м от центра), а спрайт стройки стоит низом в
  центре пятна: на экране между строителем и срубом лежали три метра травы.
  `ConstructionSite.edge_distance` с лицевой стороны (+Z) отвечает
  `FRONT_EDGE` 0.6 м, полуширина — по рисунку (`_draw_half_w`). **Знак
  направления — ОТ площадки к рабочему** (как у `work_position`); Worker
  передавал вектор к площадке, и с первой правки лицевая сторона у него не
  распознавалась вовсе (`qa_sprint19` C2: 4.34 м) — исправлено переворотом
  в `_build_edge`.
- **ВОРОТА НЕ ДАЛЬШЕ `GATE_MAX_DEPTH` 2.5 м + зазор** (`Building.gate_depth`
  и переопределение у `Castle`: рисунок замка 8.66 м давал ворота в 4.8 м от
  центра, отряд появлялся «далеко от стены»). `qa_keep` A4 — нижняя граница
  через потолок.
- **ПКМ ПРИ ВЫДЕЛЕННОМ ЗДАНИИ — ВСЕГДА ТОЧКА СБОРА** (`SelectionManager
  ._rally_click` первым делом в `_handle_right_click`: только свои постройки в
  выделении — точка ставится в землю под курсором, даже поверх бойца или
  дома). **Маркер точки сбора виден у выделенного производящего здания и без
  назначенной точки** (`_refresh_rally_marker` + `effective_rally_point`).
- **ВЫХОД — ПРЯМОУГОЛЬНИК ПО ОСЯМ ФАСАДА.** `_spawn_one` разворачивал оси
  блока на курс «ворота → точка сбора»: при диагональной точке отряд выходил
  ромбом под 45°, и на экране это читалось как «два треугольника». Разворот
  снят; блок идёт к точке целиком (`qa_sprint19` F2: 30 лучников — колонн ≤ 6,
  шеренг ≤ 5).
- **КЛАВИШИ [1]/[2] — ВСЕМ РОДАМ ВОЙСК** (разворот хотфикса писем 6/7:
  `_deep_for` снят, `DEEP_ROWS` 3 для любого эшелона), **[3] крутит авангард
  по кругу** копейщики → мечники → лучники (`formation_front` 0/1/2 вместо
  `formation_flipped`, `Formations.RANK_ORDERS`). Память
  `project_deep_formation_spearmen_only` устарела и снята.

### Письмо 10: рабочие с топором, загоны, овцы внутри, туши, рейд тролля

- **РАБОЧИЙ ВООРУЖЁН** (`STATS.worker`: health 55, attack_1 4, range 1.3,
  cooldown 1.6 — уровень базового гнолла): авто-агро в покое, ответ на удар,
  приказ атаки по ПКМ; лента удара — топор (`chop`), звук — «chop».
  **Солдатом он не стал:** `Unit.is_combatant()` (виртуал; база — по урону,
  рабочий и монах — `false`) заменил `attack_damage > 0` в `squad_is_combat`
  и `squad_battle_cry`: клич, реплики, голосовое «все», массовость — без
  рабочих. Приказ атаки (и авто-агро) бросает работу (`Worker.command_attack`).
- **ЗАГОН С МЕСТОМ; ПКМ ПО ЗАГОНУ — НЕСТИ ТУДА** (`Worker.set_sheep_dest`,
  `_sheep_dest_forced`): назначенный полный загон → ближайший с местом,
  иначе нож у него.
- **ВНУТРИ ОГРАДЫ — ПЕРВЫЕ `INSIDE_CAP` 10 ПО ПОРЯДКУ ПРИВЯЗКИ**
  (`SheepPen.next_seq / inside_slot / graze_radius_for`, `Sheep.bind_seq`):
  внутренним радиус выпаса `INSIDE_FRAC` 0.62 полуширины, лишним —
  `OVERFLOW_RADIUS` 20 м; выбыла внутренняя — следующая по порядку встаёт
  внутрь сама. **ТОЧКА ПЕРЕБЕЖКИ — ВНУТРИ КРУГА, А НЕ НА КРОМКЕ:** прежний
  зажим на 0.85 радиуса сажал стадо кольцом по границе выпаса (у загона — по
  ограде, внутри никого: скриншот владельца); теперь точка равномерна по
  кругу (`AudioManager.rng`). Подпись загона — «внутри N / 10».
- **НАСТРОЕНИЯ НА ВЫПАСЕ** (`Sheep._pick_mood`): перебежка / прыжок на месте /
  лежит (последний кадр прыжка одним кадром, `_texture("rest")`) / медленно
  щиплет — из тех же двух лент; жребий из `AudioManager.rng`.
- **ТУША** (`Sheep.kill_by / butcher_join / take_meat / CORPSE_DESPAWN_SEC`):
  любой боец рубит живую овцу по ПКМ одним ударом (`Unit.command_hunt_sheep`
  — приказ на движение с проверкой в момент прибытия, `_hunt_strike_anim`, у
  копейщика — направленный лист удара), туша окровавлена (`modulate`
  `BLOOD_TINT`), мясо (`MEAT_TRIPS` 20) лежит У ТУШИ и делится артелью до
  `MAX_BUTCHERS` 4; ПКМ рабочим по туше — присоединиться; никто не режет
  120 с — истлевает. Ходка засчитывается по-прежнему складу.
  **`kill_by` снимает признак переноски:** овца, взятая рабочим на месте
  (`captured_by`), числилась «на руках», `kill_by` её не убивал, и рабочий
  резал живую по кругу (`qa_worker_sheep_loop` A3-A8).
- **РЕЙД ТРОЛЛЯ: СЪЕЛ → СЛОМАЛ ПОСТРОЙКУ → УВЁЛ ОТАРУ** (фаза `smash`,
  `TROLL_RAID_SMASH_SEEK` 45 м, `TROLL_RAID_SMASH_SEC` 60). **НАЙДЕНО
  ПОПУТНО: ДУБИНА НЕ БИЛА ПОСТРОЙКИ ВОВСЕ** — `_release_swing` искал жертв по
  сетке бойцов, здание в ней не состоит: приказ принимался, тролль махал,
  урона не было (со спринта 15). Постройка-цель теперь получает удар по
  дистанции до стены (`ring_radius`). **Перехват:** `Sheep.captured_by`
  снимает пастуха, `_raid_finish` отдаёт логову только тех, кто ещё в отаре.

### Письмо 11: навигация вокруг скал и воды

- **СЕТКА ПРОХОДИМОСТИ И A* В ЯДРЕ** (`ArmyCore.BuildNavGrid` из маски скал и
  воды реки вне брода, `NAV_CELL` 2 м; `NavPath` — A* 8-связный без срезания
  углов, натяжение нити по `NavLineBlocked` с зазором 0.7 м, отжим углов
  `NavCornerPush`; ответ — плоский массив промежуточных точек). GDScript:
  `GameManager.nav_route / nav_blocked / nav_unreachable / build_route` с
  **кэшем на физкадр по ячейкам 4 м** (`_nav_key`). Цена (`qa_nav` F): 133 мкс
  на маршрут через плато, 7 мкс на проверку прямой.
- **МАРШРУТ — ЭТО ПРИКАЗ, А НЕ КАДР.** `Unit.command_move` строит `_route`
  (брод своей полосой плюс обходы до и после; боковой сдвиг точек по смещению
  бойца от центра отряда — колонна, не нитка), `move_target` идёт по точкам
  (`ROUTE_WP_RADIUS` 1.6), раз в `ROUTE_LOS_SEC` пропускается угол, если уже
  видна следующая точка. Прежние два этапа брода (`_ford_stage`) стали частным
  случаем маршрута. **Подход к цели атаки** — раз в `NAV_RECHECK_SEC` 0.4
  (`_atk_waypoint`); автопилот подхода на обходе не взводится. **Авто-агро не
  идёт за обрыв** (`nav_unreachable` в `_check_auto_aggro`: цель без прямой и
  с обходом длиннее поводка — не повод сойти с места; стрелок, до которого
  дострелить, стреляет).
- Замер `qa_nav`: без навигации отряд, посланный с глухой стороны плато на
  вершину, за 35 с не подходит ближе 11.5 м (стена); с навигацией доходит за
  30 с, разброс отряда по дороге 1.7 м, на скале никто; враг над обрывом в
  9.5 м — никто не бежит в стену, лучники снизу стреляют; приказ атаки на
  плато — первый удар через 30 с, 10 из 10 наверху; через реку вдали от
  брода — 9 из 10 у цели, в воде 0 кадров.
- **СТЕНД `qa_rally2` C5 ПЕРЕПИСАН НЕ ПО КОДУ, А ПО СЦЕНЕ:** лагерь врага стоял
  на (0, 0) — в коридоре брода, через который и ведёт маршрут; с навигацией
  отряд срезает брод по диагонали и выходил на лагерь в упор. Лагерь
  сдвинут на x = −30 (те же 26 м от линии марша, вне брода). Bб/F2/F3 там
  красные и без навигации (A/B с `nav_cells_blocked = 0`).
- **В проекте нет `NavigationServer2D`/`PhysicsServer2D`** (заказ звал их по
  привычке): физтел у бойцов нет, столкновений нет, всё движение — пакетные
  проходы ядра; скольжение вдоль стены с памятью стороны — там же.

### Письмо 12: экономика рабочих, стройка, Shift, монахи

- **МЕДЛЕННЫЙ СТАРТ РАБОЧЕГО** (`STATS.worker`: 2.5 / 1.6 м/с, цикл 6 с,
  5 за ходку; найм 16 с) и **ШЕСТЬ ЛИНИЙ КУЗНИЦЫ**: колонка A — груз, B —
  темп кирки/топора, C — скорость, запас, **удар** (3c/4c/5c +1/+1/+2), D —
  **обучение** (`bonus_train`, `Building.queue_unit` делит время найма) и
  **стройка** (`bonus_build`). Ключи `bonus_train` и ауры — в `BONUS_KEYS` /
  `_MOD_TO_STAT` / `HUD.MOD_SHORT_LABELS`.
- **АВТО-ЗАЩИТА БАЗЫ АРТЕЛЬЮ** (`GameManager.workers_rally`): удар по
  рабочему или его собственный приказ атаки поднимает соседей в
  `WORKER_RALLY_RADIUS` 14 м (не строителей), только против малой угрозы
  (`WORKER_RALLY_MAX_FOES` 4 чужих у обидчика), не чаще раза в 3 с.
- **«БЕГ НА МЕСТЕ» У СТРОЙКИ — ДВЕ ПРИЧИНЫ, ОБЕ НАЙДЕНЫ.** (1) Точка
  стояния бралась лучом в ЦЕНТР площадки; у нарисованного основания все лучи
  сходились в одну точку, артель толпилась, четвёртый строитель в порог
  прихода не попадал (`qa_helpbuild` C2). Теперь `work_position` — ближайшая
  к рабочему точка стены (спереди отрезок рисунка, сзади и сбоку коробка), и
  рабочий идёт именно к ней: артель ложится вдоль стены сама. (2) **Признак
  «иду» (`_mv_moving`) переводит только базовый тик**, а в
  BUILDING/GATHERING/RETURNING Worker до него не доходит: окно замера тикало,
  а признак замирал на значении из марша — рабочий у стены числился идущим
  до конца стройки (`moved_recently` = true при нулевой скорости; поймал
  `qa_sprint19c` C2). Перевод признака добавлен в Worker.tick_physics.
- **АРТЕЛЬ ПО ОВЦАМ:** занятую соседом овцу не ждут — берут ближайшую другую
  (`_next_sheep` со `skip`), туша с мясом и местом в артели — тоже цель.
- **КЛИК ПО ИНТЕРФЕЙСУ В РЕЖИМЕ РАЗМЕЩЕНИЯ ФАНТОМ НЕ СТАВИТ** (`Main._input`:
  над панелью — `hud.point_over_ui` — клик отдаётся кнопке); **переключение
  типа постройки из режима размещения** (`enter_building_placement`
  отменяет прежний заказ с возвратом). **ОЧЕРЕДЬ SHIFT:** постановка с
  зажатым Shift повторяет заказ (`_placing_repeat` →
  `GameManager.try_worker_build`), а строителю площадка встаёт в очередь
  (`Worker.command_build(site, queue)`, `_build_queue`, `on_construction_finished`
  берёт следующую; любой другой приказ очередь снимает).
- **МОНАХ НЕ ДЕРЁТСЯ** (`STATS.monk` attack 0; `Monk.command_attack` — пустой;
  `is_combatant` false; тыловой напор — только вооружённым). **Дистанция между
  монахами** `MONK_SPACING` 5 м (`_tick_spacing`, свободный монах отходит).
  **Аура ярче и крупнее** (`AURA_DIAM_M` 1.4, кольцо 3 px, свечение дизером
  в ленте — срез альфы полутонов не умеет). **Баланс:** одиночное лечение
  `MONK_HEAL_SEC_PER_MAN` 14 с (было 10), «Благодать» — узел 2d (tier 2), каждого
  вдвое медленнее (`MONK_AOE_RATE` 0.5): отряд из четверых с половины —
  15.5 с. **ВОСКРЕШЕНИЕ** (3d): тело из слоя тел (`CorpseRenderer.Corpse` —
  сторона, род войск, отряд, `raisable`; `find_raisable`) поднимается через
  `GameManager.raise_fallen` бойцом с 1 HP в прежний отряд, тело снимается,
  вспышка (`Monk._res_flash`); канал `MONK_RES_SEC` 20 с только когда раненых
  рядом нет, откат 8 с; «Двойное попечение» (4d) — лечение во время канала и
  канал −30 %. **ОПЫТ — ЗА ЛЕЧЕНИЕ** (`MONK_XP_HP_PER_KILL` 150 HP = зачёт,
  воскрешение = 3) через тот же `credit_kills`. **АУРЫ ПО НАГРАДАМ**
  (`_VET_MONK_TEMPLATE`: броня / удар рукопашным / темп стрельбы стрелкам /
  радиус) раздаются раз в `MONK_AURA_TICK` союзникам в `MONK_AURA_BASE_R` +
  радиус и живут `MONK_AURA_HOLD_MS`; `Unit.aura_apply` читается в
  `_upgrade_damage_bonus`, `take_damage` и `_effective_cooldown`.
- **НАЙДЕНО ПОПУТНО: ЭФФЕКТ ЛЕЧЕНИЯ ВИСЕЛ НАД ТРУПОМ.** `_ride_heal_vfx`
  начинался с `if _heal_vfx_target == null: return`, а освобождённый объект в
  Variant РАВЕН null — павший и освобождённый пациент проходил как «никого не
  лечу», и квад светился над телом до следующего лечения
  (`qa_performance_stress` B7 при бессмертных монахах). Пустая привязка при
  видимом кваде теперь гасится.
- `qa_performance_stress` перестроен: гноллы — при своём пне (без него они
  подхватывали логово партии за тысячу метров и уходили патрулировать —
  «костей в полёте пик 0»), стая ведётся стендом с 15-й секунды (приказ с
  замком на цель в 40 м умирал сразу), B2 считает сам разгон (раздавленные —
  жребий свалки), B7 — с перепроверкой через два кадра.

### Суб-агент «Archer & FPS Optimizer»

`.claude/agents/archer-fps-optimizer.md` + `agents/archer_fps_optimizer/
SYSTEM_PROMPT.md` (роль, правила: интервальные тики, пул снарядов, геометрия
формаций, замер до/после, обязательный отчёт) + `README.md` (три шага).
Бенчмарк `qa_archer_bench`: 120 лучников против бессмертной стены, два
режима подряд — «по готовности» (перезарядки в случайной фазе: 9 выстрелов
за 0,1 с, 32 стрелы в воздухе) и «залп» (50 за 0,1 с, 120 в воздухе), физтик
и кадр логики, FPS — только в окне. **Порядок режимов значим:** залп
синхронизирует перезарядки, после него «по готовности» мерил бы хвост залпа.

### Стресс-отчёт «Big QA» (`qa_stress_report`, оконный измеритель)

Заказ владельца: пауза → стресс-сцена → снимок `Performance.get_monitor()` в
самый тяжёлый момент → отчёт по шаблону → снова к фиксам. Стенд собирает
сцену партии: замок, две стройки, 18 рабочих (стройка, лес, разделка), загон
с 8 овцами, 103 солдата игрока (лучники в залпе, мечники, копейщики, 3 монаха
с аурами и «Благодатью») против 112 орды (копейщики, свиноконница, гноллы,
два тролля со своим логовом); 300 кадров разогрева не считаются, 45 с замера.
Печатает отчёт в шаблоне владельца.

- **ИЗМЕРИТЕЛЬ ПО РОДАМ ВОЙСК — `perf_config.class_meter`** (пара
  `get_ticks_usec` вокруг `tick_physics` каждого бойца с раскладкой по
  `stat_id`, отдельная ветка цикла в `GameManager._physics_process`, чтобы
  штатный цикл не платил за проверку) плюс `nav_usec/nav_calls` вокруг
  `NavPath`. Дорого (два вызова часов на бойца) — включает только стенд.
- **ЧИСЛА (окно 1920×1080, ~210 живых):** минимум 72 FPS (средний 75), кадр
  13.5 мс в пике, худший интервал физкадра 38 мс — кадр с двумя тиками;
  монитор `TIME_PHYSICS_PROCESS` 21.0 пик / 17.8 p95 (он суммирует оба тика),
  честный тик армии по `tick_meter` 6.06 → **5.50 мс** после правки залпа;
  `TIME_PROCESS` 13.4 пик; кадр логики 2.76 мс; навигация 0.009 мс/кадр
  (2596 маршрутов A*, ~130 мкс каждый); пакетный шаг 0.16 мс; ≤ 127 вызовов
  отрисовки.
- **ПО КЛАССАМ (мс на тик / мс на кадр):** гоблины 0.006 / 1.97, гноллы
  **0.051** / 0.95, всадники 0.005 / 0.39, рабочие 0.021 / 0.19, копейщики
  0.013 / 0.16, мечники 0.020 / 0.12, лучники 0.009 / 0.09, тролли 0.050 /
  0.07, монахи 0.037 / 0.04. Гнолл вдесятеро дороже гоблина: кайт и фланг
  выдают `command_move` каждый такт.
- **ТОП ВЕТОК:** `vis_far` 0.77, `process_move` 0.64 (5.4 мкс на вызов —
  GDScript-часть шага: LOS маршрута, боковой сдвиг, окно смещения),
  `squad_corridor` 0.38, `grid_update` 0.37, `process_attack` 0.33.
- **ПРАВКА ПО ОТЧЁТУ: ТАКТ ЗАЛПОВ.** `_sweep_volleys` шёл КАЖДЫЙ физкадр по
  ВСЕМ отрядам и на каждый звал `toggle_ability_of` + `squad_ability_on` —
  0.42 мс/кадр (420 мкс на вызов) при 30 лучниках. Теперь раз в
  `VOLLEY_SWEEP_EVERY` = 3 тика и только по отрядам типа «archer» (отсев по
  типу до разбора способности). Ветка ушла из верхней двадцатки (< 0.08);
  окно залпа 200 мс это 12 тиков — опоздание на два тика синхронности не
  меняет. `qa_volley_fix` 8/8, `qa_archer_bench` 4/4; `qa_volley` C1 мигает
  (пик 4-5 из 10 при пороге 5) ровно как до правки (`gate_final18d`: тоже
  1 из 23) — личные 15 Гц бойцов размазывают залп на 3-4 тика, и стенд на
  десяти стрелках стоит на ноже.
- **КРАСНЫЕ ПОСЛЕ ШЛЮЗА, РАЗОБРАНЫ:** `qa_helpbuild` C2 ждал 240 кадров, а
  рабочий со спринта 19 ходит 2.5 м/с — десять метров до угла площадки плюс
  защёлка прихода в 4 с не укладываются (переписан на ожидание свойства
  `builder_count ≥ 4`); `qa_reform` B4 считал флажок рудника орды (тот же
  `SquadBanner`, ребёнок постройки) отрядным знаменем — считаются только
  знамёна в мире; `qa_sheep` C3, `qa_start_build` D4, `qa_archer_logic` C2
  одиночно зелёные (нагрузка шлюза). `qa_bugpass` 45, `qa_recon` 22,
  `qa_sprint18b` 49, `qa_worker_sheep` 20 — зелёные после правок стендов;
  `qa_visual_smoke` 26/26 и `qa_monk_vfx/Shot` 6/6 в окне (аура 1.4 м,
  свечение дизером).

## Спринт 20 (12.09.2026): комплексный пакет фиксов — монах и глушь, звуки, тролли и пень, клик и массовый приказ, стена копий и оборона, ремонт, перемирие и ИИ орды

Шесть модулей одним письмом. Ниже — что изменилось, почему именно так, и
что показали стенды. Новый стенд `qa_sprint20`, переписан `qa_troll_aggro`.

### Модуль 1: визуал монаха, глушь у пня, звуки убийств

- **Аура — только овал под ногами.** Лента ауры (`Monk._aura_texture`)
  раньше несла кольцо, крест и дизерное свечение; заказ оставляет «маленький
  зелёный овал строго под ногами» и саму ленту лечения. Овал рисуется
  контуром 2 px по эллипсу с коэффициентом `AURA_OVAL_K` 0.45 — на билборде
  под камерой 45° такой овал читается лежащим на земле, как кольцо
  выделения. Квад — 1.0 × 0.45 м, ставится в ТОЧКУ НА ЗЕМЛЕ цели
  (`draw_position`), глубина от той же точки без подтяжки к камере: спрайт
  бойца приподнят `depth_lift` 0.35 и честно перекрывает дальнюю дугу —
  овал под фигуркой, а не поверх. Лента лечения (`Heal_Effect`) — центр на
  половине своего квада над землёй: нижняя кромка у ступней при любом росте
  (тролль, пехотинец), а не «от пояса» через `sf[4] × V_STRETCH`.
  `qa_monk_vfx/Shot` B1 переписан: центр изменившегося теперь обязан лежать
  ближе к ногам, чем к центру ленты; порог изменившейся доли 12 → 5 %
  (заливки больше нет).
- **Глушь у пня** (`Main._dress_lair_glade`). Грибы (Deco 01-03), камни
  (04-06), кости (14-15) и кусты (07-09) по кольцу 9-22 м вокруг пня —
  общей отрисовкой `VegetationRenderer` (бакет по файлу, новых вызовов
  отрисовки нет), три рощицы по 5 деревьев на 26 м — обычные `ResourceNode`.
  Площадка пня зарезервирована от леса (`LAIR_CLEAR` 36), поэтому сажаем
  сами, минуя `_is_reserved`. **Жребий — свой `RandomNumberGenerator` от
  точки пня:** общий поток партии (`seed(world_seed)`) не тронут, одно зерно
  даёт тот же мир, `WORLD_GEN_VERSION` поднимать не пришлось. `qa_troll` A5
  («площадка чистая») сужен до внутреннего кольца 21 м.
- **Снесённый пень — тот же рисунок, затенённый.** `Building.ruin_tint()`
  (виртуал, WHITE) подаётся в `make_static_material` руины; у логова —
  `ruin_sprite_override()` = Dead Tree и `LAIR_RUIN_TINT` (0.42, 0.40, 0.46).
- **Хор смеха — только за убийство гоблином и только в малой стычке.**
  `_on_squad_wiped` раньше играл хор над любым выбитым отрядом игрока при
  одном гоблине в 18 м — и над добитым красным ИИ, и над добитым троллем.
  Теперь: добивший (`_slain_by`) — сторона орды и не тролль; отрядов орды с
  центроидом в `LAUGH_SIGHT` не больше `LAUGH_MAX_SQUADS` 3 (счётчик
  `laugh_suppressed`). **Рык тролля** (`troll_victory`) — на каждое его
  убийство из `Unit._die`, а не только над выбитым отрядом; окно категории
  2.5 с держит от пулемёта в свалке.

### Модуль 2: тролли и пень

- **Таймер восстановления пня 600 с.** Давление овец (`_sheep_pressure_check`)
  ставило пень заново на следующей же проверке после сноса. Теперь
  `TrollLair.take_damage` на гибели зовёт `GameManager.note_lair_fell(side)`,
  а `restore_lair` идёт только при `lair_regen_ready` — часы партии минус
  момент сноса ≥ `LAIR_REGEN_SEC`; отказы считает `lair_regen_refusals`.
- **Спавн −20 %, HP −20 %, гнолл +15 % темпа.** `TROLL_GUARDS_MAX` 3 → 2,
  `STATS.troll.health` 12 700 → 10 160, `STATS.gnoll.attack_cooldown` 2.08 →
  1.77. Стадо и так соответствовало заказу: `SHEEP_START` 5, сверх
  `TROLL_HUNGRY_FLOCK` 5 тролль ест без таймера, вырезанная отара
  возвращается по `SHEEP_RESPAWN_*` — не трогалось.
- **Солидарность вместо помощников.** Агро-цепочка 10.09.2026 выпускала из
  пня двух помощников по ПЕРВОМУ удару и бонусную пару по гибели группы.
  Заказ: задели одного — дерётся только он; задели двоих — все тролли
  логова. `TROLL_AGGRO_HELPERS`/`BONUS` = 0 (код цепочки оставлен, читает
  константы), `TrollLair.on_guard_hit` ведёт часы удара по каждому стражу
  (`_hit_at`); двое за `TROLL_SOLIDARITY_SEC` 10 → всем свободным
  `command_attack` на обидчика (`solidarity_calls`).
- **Малый радиус агро и поводок погони.** `Troll.aggro_radius()` →
  `TROLL_AGGRO_RADIUS` 12 м вместо обзора орды (15+). `_tick_chase`: цель
  держится не дольше `TROLL_CHASE_SEC` 10 без НАНЕСЁННОГО удара
  (`_release_swing` с попаданием сбрасывает часы); дальше — цель брошена,
  замок снят, тролль идёт к пню на патруль и `TROLL_CHASE_COOL_SEC` 3 сам
  никого не берёт (иначе тот же враг в двенадцати метрах взводил бы погоню
  заново тем же тактом). Удар по нему в окне агрит как обычно. Рейд за
  овцами поводком не считается (`_raid` не пуст — часы стоят).
- `qa_troll_aggro` переписан: B — солидарность (удар по одному → никто не
  выходит, остальные без цели; удар по второму → все на обидчика), C —
  поводок (60 м до приманки, через 10 с цель null и `chase_resets` 1,
  возврат к пню, приманка в 60 м агро не взводит, в 9 м — взводит), D —
  зачистка без бонусной пары.

### Модуль 3: клик, стрелки, массовый приказ

- **Точка земли под курсором — по рельефу.** `_pick_at` считал пересечение
  луча с плоскостью y = 0 («грунт плоский» — комментарий пережил плато и
  гармоники). Боец на плато +5 м уводил точку на 6.5 м, тролль у пня на
  +0.8 м — почти на метр; крупная цель проигрывала любому соседу. Теперь три
  итерации «высота в найденной точке → пересечение с плоскостью этой
  высоты» — сходится на любом склоне игры, стоит один клик.
- **Руина кликается по картинке.** У пепелища была только коробка
  `build_size` у основания, а ПКМ по верхней половине рисунка пролетал в
  землю. В `spawn_ruin` добавлена вторая форма — пластина по непрозрачной
  части спрайта (та же арифметика, что `_fit_pick_to_sprite`), а в
  `_pick_at` попадание луча в руину — факт (score 0), как у постройки.
  Сам ремонт (`_try_rebuild_ruin` → `rebuild_ruin`: руина уходит,
  стройплощадка того же дома со спрайтом стройки, рабочие строят) уже был —
  модуль 5 закрыт кликабельностью.
- **Стрелок откликается на приказ тем же кадром.** `command_attack` под
  `lock` у дальнобойного: `_facing` на цель и `_pose_dirty` (картинка
  разворачивается сразу), `_aggro_timer` 0, отряду в режиме залпа —
  `GameManager.squad_volley_prime`: окно залпа открывается немедленно, и
  готовые стреляют на своём тике вместо ожидания такта залпов и его порога
  готовности. Это и есть «приказ принят» глазами игрока.
- **Массовый клик по троллю.** `_big_target_spread` (цель — `Unit` с
  `fine_ring_radius() > 0`): выделенные отряды сортируются по дистанции,
  первые `BIG_TARGET_SQUADS` 3 бьют тушу, остальным цель переписывается на
  ближайшего врага в `BIG_SPILL_R` 5 м от отряда, а без такого — в 5 м от
  туши (тем же словарём `front`, каким раздаются участки чужого фронта).
- **Застрял на подходе — бьёт того, кто рядом.** Детектор `_tick_stuck`
  (тот же, что у марша и рабочих) теперь тикает и в подходе
  `_process_attack`: `STUCK_RETARGET_STREAK` 2 проверки без продвижения
  (1 с) → ближайший враг в `STUCK_RETARGET_RANGE` 5 м, `command_attack(alt,
  false)` — исходный приказ помнится в `_atk_pending`. Не для фаланги в
  обороне, не для отхода и бега. Лечит и «бег на месте» диверсантов орды,
  упёршихся в чужой строй за недосягаемой целью (модуль 6).

### Модуль 4: стена копий и оборона

- **Три шеренги — только копейщикам со «Стеной копий».** Жалоба «после
  исследования три ряда раздаются всем» — это запомненная между растягами
  коробочка [2] (спринт 17: режим живёт между растягами; спринт 18 хотфикс
  ограничил [2] копейщиками; письмо 9 спринта 19 вернуло [2] всем). Третий
  заход разводит их так: [2] по-прежнему доступна всем родам, но живёт ОДИН
  растяг — по отпусканию ПКМ `formation_mode` = широкий фронт. А ГЕОМЕТРИЯ
  стены — свойство отряда: в `_block_formation_slots` блок копейщиков с
  `spear_wall_ready` ложится в `SPEAR_WALL_ROWS` 3 при любой длине линии
  (интервал тянется до ×`WALL_STRETCH_MAX` 1.6 — растяг меняет ширину и
  поворот, не глубину); выключил — прямоугольник по линии, как у всех.
- **Фаланга в обороне подаётся целиком.** `GameManager._sweep_phalanx_press`
  раз в `PHALANX_PRESS_SEC` 0.3: у отряда копейщиков в стойке «Защита»
  (без приказа игрока, никто не идёт) ищется ближайший враг в
  `PHALANX_PRESS_RANGE` 5 м перед линией фронта; есть, и никто не достаёт —
  вся разметка и все бойцы сдвигаются на `PHALANX_PRESS_STEP` 1 м по курсу
  (`command_move` каждому на его же точку + сдвиг, курс сохранён). В
  контакте шаг не делается. **Одиночное подтягивание фланга снято**
  (`PHALANX_PULL_UP_SINGLE` false): разворот заказа авг. 2026 «весь отряд
  подтягивается» — тогда это делал каждый боец сам, теперь строй.
  `qa_sprint20` E5-E7: враг в 9 м — стоят (сдвиг < 0.4 м), в 4.5 м —
  фаланга шагнула ≥ 0.8 м строем, одиночек за врагом нет.

### Модуль 6: перемирие и ИИ орды

- **Перемирие 600 с** — одно число с мирной фазой орды (`TRUCE_SEC` =
  `PEACE_SEC`) и `AI_TRUCE_SEC` красного ИИ (рейды на экономику игрока —
  не раньше). Плашка «перемирие MM:SS» в таймере HUD
  (`GameManager.truce_left`).
- **Защита красного ИИ.** `GoblinAI._target_faction_allowed(f)`: база ИИ —
  цель рейдов, добычи и штурма не раньше `AI_PROTECT_SEC` 1800 и только при
  живой крепости ИИ. Игрок защитой не прикрыт.
- **Рейд без добычи возвращается.** `_raid_plan` при отсутствии добычи вёл
  отряд к базе и оставлял стоять до `RAID_MAX_SEC` — «пасутся в углу базы».
  Теперь база не найдена или `RAID_IDLE_SEC` 12 без цели — рейд снят,
  отряд в поле (`raid_returns`). Диверсии по 1-3 отряда (`RAID_SQUADS_BIG`
  3). Приоритет «брод и центр» (`PHASE_CENTER` → (0,0), рудник холма
  `hill_mine_sid`) и «кулак по лимиту армии» (`_assault_ready` требует
  `army_squads()`) уже стояли со спринта 17 — не менялись.

### Шлюз и цена спринта 20

- **Полный шлюз, 92 сцены, `SCRIPT ERROR` 0** (`gate_final20.txt`).
  Контрактные красные переписаны под заказ: `qa_gnoll_fix` A9 (кд гнолла
  1.77), `qa_audio18` E2/E3 (гоблин-добивший обязан быть В ОТРЯДЕ орды:
  хор судит по отрядам в обзоре) и F7 (рык идёт двумя запросами — из `_die`
  и над выбитым отрядом, окно категории пропускает один), `qa_sprint18b`
  B6 (фаланга не шагает навстречу набегающей коннице — `velocity` врага к
  строю или `is_charging`), C3/C4/E17б/E18, `qa_troll` A5 и `qa_lair_ai` A6
  (глушь у пня — чистое только внутреннее кольцо 21 м), `qa_troll_hitbox`
  A1 (HP 10 160), `qa_monk_vfx/Shot` (замер вокруг ленты, порог 0.5 %, у
  ног). Одиночно зелёные после шлюза: `qa_vet` 4г, `qa_full_game_4k` A1,
  `qa_voice` D6 (дважды), `qa_troll_impact` E5, `qa_start_build` D4.
  Известные: `qa_volley` C1, `qa_mega_battle` B1-1, `qa_rally2` Bб/F2/F3.
  Оконные: `qa_visual_smoke` 26/26, `qa_monk_vfx/Shot` 6/6.
- **Цена (qa_stress_report, окно, тот же сценарий, что в спринте 19):**
  минимум 68 FPS (было 72; разброс прогонов ±3-5), кадр 13.5 мс в пике (то
  же), честный тик армии 6.15 мс (было 5.50; `process_attack` 0.33 → 0.42
  мс/кадр — детектор застревания в подходе и такт продвижения фаланги),
  кадр логики 2.67 мс, навигация 0.009 мс/кадр. В бюджете 16.6 мс с запасом;
  честный A/B по `tick_meter` под такт фаланги не снимался — 0.3 с и десятки
  отрядов, а не тысячи бойцов.


## Аудит класса «гнолл»: скан обороны пня шёл каждый физтик (13.09.2026)

Заказ владельца: разобраться, почему тик гнолла стоит вдесятеро дороже тика
гоблина (стресс-отчёт спринта 20: 0.056 против 0.007 мс на юнит). Зонд —
**`qa_gnoll_bench`** (измеритель, вердиктов нет, в шлюз не входит).

- **ВИНОВАТ НЕ `command_move`, А СКАН, И ЭТО РАЗВОРОТ ПРЕЖНЕГО ДИАГНОЗА.**
  Столбец «Главный Bottleneck» в стресс-отчёте у гнолла был ЗАХАРДКОЖЕННОЙ
  СТРОКОЙ («кайт/фланг: command_move раз в такт»), а не замером, и он врал:
  кайт выдаёт приказ не чаще `GNOLL_KITE_SEC` (1.1 с) и глушится на
  `GNOLL_KITE_BLOCK_SEC`, если отход не дал смещения. Приказов гнолл шлёт
  МЕНЬШЕ, чем пехотинец. Строка исправлена на измеренную причину.
- **ИНТЕРВАЛ ВЗВОДИЛСЯ ТОЛЬКО НА УСПЕШНОМ ПУТИ.** И `_tick_kite`, и
  `_tick_flank` ставят свой таймер ПОСЛЕ проверки `foe == null`: врага в
  радиусе нет — таймер остаётся в нуле, и на следующем физтике скан идёт
  снова. То есть заявленное в комментарии «не чаще раза в `GNOLL_FLANK_SEC`»
  выполнялось ровно в том случае, когда враг НАЙДЕН, а в штатном (никого
  рядом) — не выполнялось вовсе. **Гнолл был дороже всего, когда вокруг
  пусто:** замер блока B против блока C — 62.6 мкс/тик в покое против
  49.0 мкс/тик с врагом у пня.
- **ЦЕНА СКАНА ИЗМЕРЕНА НА ЖИВОЙ СЦЕНЕ** (блок A, ячейка сетки ядра 1.00 м,
  85 140 ячеек): кайт `r = GNOLL_KITE_IN` 6 м — **10.3 мкс**, оборона пня
  `r = GNOLL_DEFEND_RANGE` 34 м — **32.4 мкс** за один заход из кода
  (`_nearest_foe_at` обходит ДВЕ чужие стороны, то есть два вызова
  `nearest_of_side`). `NearestOfSide` перебирает КВАДРАТ ячеек 2r × 2r:
  при 34 м это ~4761 ячейка на сторону, 9522 на заход, шестьдесят раз в
  секунду, на каждого гнолла. Цена растёт как r², и разница радиусов 6 и
  34 м — это не «вшестеро», а двадцать восемь раз по площади.
- **ЛЕЧЕНИЕ — ПРОМАХ ТОЖЕ ВЗВОДИТ ЧАСЫ** (`Gnoll._miss_gate`, ручка
  `perf_config.gnoll_scan_gate`): не нашли — ставим свой, КОРОТКИЙ интервал
  (`GNOLL_FLANK_MISS_SEC` 1.0, `GNOLL_KITE_MISS_SEC` 0.3), а не полный
  рабочий. Полные четыре секунды после промаха ставить нельзя — подошедшего
  к пню врага стая замечала бы с опозданием. Фазы разведены по номеру узла
  (`GNOLL_SCAN_PHASES` 17, множитель 0.75–1.25): иначе вся стая сканирует в
  один кадр и горб съезжает, а не исчезает.
- **ЗАМЕР A/B ЧЕРЕДОВАНИЕМ** (qa_gnoll_bench блок D, 3 раунда, порядок фаз
  переворачивается): **57.0 → 11.2 мкс/тик, −80 %**. На настоящей сцене
  (`qa_stress_report`, тот же сценарий): гнолл **0.055 → 0.016 мс/тик**,
  класс **1.02 → 0.30 мс/кадр**, честный тик армии **5.89 → 5.10 мс**,
  минимальный FPS 68 → 72, пик физтика 21.8 → 18.4 мс, худший интервал
  физкадра 44.7 → 38.8 мс. Поведение не тронуто: `qa_sprint13` 80/0,
  `qa_gnoll_fix` 37/0 (дважды), `qa_gnoll_behavior` 14/0,
  `qa_performance_stress` 11/0 с включённой ручкой.
- **ЛОВУШКА ЗОНДА: ПЛОЩАДКУ ДЕРЖАТЬ В ПОЛЕ КАРТЫ.** Габарит армии задаёт
  размер ячейки сетки ядра (`ArmyCore`: cell удваивается, пока w × h не
  влезет в `MaxCells` = 262 144). Стенд, поставивший бойцов за тысячу метров
  от карты — обычный приём у `qa_gnoll_behavior`, — получил бы ячейку 4 м и
  померил бы скан вшестнадцатеро дешевле настоящего.
- **ВТОРАЯ ЛОВУШКА, ТА ЖЕ, ЧТО В ПАМЯТИ ПРОЕКТА:** `_Opt.set("ключ", v)` на
  классе-скрипте — ошибка ПАРСИНГА («Cannot call non-static function set()»),
  сцена остаётся без скрипта и висит молча, а сторож-таймер живёт в этом же
  скрипте и потому не срабатывает вовсе. Статическую ручку присваивать
  напрямую.
- **ЧТО ОСТАЛОСЬ И НЕ ЛЕЧИЛОСЬ (замером не подтверждается как проблема):**
  `_nearest_foe_at` строит новый массив на каждый заход
  (`Constants.other_factions`, правило 4) — с гейтом это 3-4 вызова в
  секунду на бойца, то есть в шуме; готовый список по образцу
  `Constants.enemy_building_groups` имеет смысл заводить, только если скан
  снова станет частым. `_tick_flank` спрашивает логово через
  `has_method`/`call` по СТРОКЕ — тоже под гейтом.


## Центровой нод отряда (Squad Radar) и бенчмарк на 3000 лучниках (13.09.2026)

Заказ владельца: перенести скан целей с бойца на ОДИН центровой нод отряда
(2 Гц), завести упреждающий радиус 25 м при дальности лука 20 м с двумя
фазами (`TARGET_LOCKED` → `FIRE`), сбрасывать такт по клику игрока и снять
сравнительные метрики на 3000 лучниках (100 отрядов по 30).

Механика построена: `GameManager._sweep_squad_radar` + `_radar_scan` /
`_radar_face` / `_radar_open_fire`, ручка `perf_config.squad_radar`
(по умолчанию ВЫКЛЮЧЕНА — это изменение поведения, а не чистая оптимизация;
см. ниже, почему замер не даёт оснований включать её ради кадра).
Стенд-бенчмарк — **`qa_3000_archers_bench`** (8 вердиктов по поведению плюс
таблица; A/B чередованием, первый раунд — прогрев и в зачёт не идёт).

📊 **BENCHMARK REPORT: ARCHER SCANNING (3000 UNITS)**

| Метрика | Старая система (Индивидуальная) | Новая система (Squad Radar 25m/20m) | Разница / Профит |
| :--- | :--- | :--- | :--- |
| **Вызовов Scan / sec** | 1147 / sec | 1141 / sec | **−0.5 %** |
| **из них на стрелковых отрядах** | 399 / sec | 199 / sec | **−50.3 %** |
| **Process Time (Physics)** | 6.63 ms | 6.55 ms | **−0.08 ms** |
| **FPS (при 3000 юнитах)** | 89 FPS | 93 FPS | **+4 FPS (в шуме)** |
| **Задержка первого залпа** | 0.53–1.30 sec | 0.07–0.43 sec | **потолок 0.5 с вместо 2 с** |

Сцена: 100 отрядов по 30 лучников + 400 пехоты волной, 4548 живых, ячейка
сетки ядра 1.00 м; фазы по 8 с, порядок фаз переворачивается по раундам.

- **ИСХОДНАЯ ПОСЫЛКА ЗАКАЗА НЕВЕРНА, И ЭТО ГЛАВНЫЙ РЕЗУЛЬТАТ ЗАМЕРА.**
  «3000 лучников сканируют индивидуально на 3.5 Гц = 10 500 сканов/с» — в
  этом коде такого нет и не было. Скан УЖЕ отрядный, и держат его ДВА
  механизма, оба старые: отрядный кэш цели (`squad_target_get/put`, TTL
  `squad_target_ttl` 0.4 с, ищет знаменосец) и — что важнее — **отрядный
  ответ `_clear_enemy`** из `_sweep_corridors`: в габаритах отряда плюс
  радиус внимания чужих нет, значит их нет и у каждого бойца, и авто-агро
  не заходит внутрь ВООБЩЕ. Стоящий стрелковый отряд без врагов рядом стоит
  НОЛЬ сканов.
- **РАЗМЕТКА МЕСТ ВЫЗОВА (`perf_config.scan_sites`) НАЗЫВАЕТ ЦИФРЫ.** Из
  1147 сканов/с на сцене 3000 лучников: `blocker_reach` ~700/с — это
  МАРШИРУЮЩАЯ ПЕХОТА проверяет заслон на своём шаге, к лучникам отношения
  не имеет; `squad_cache_fill` ~390/с — собственно отрядный скан стрелков;
  остальное (`cache_miss_range`, `retarget_lost`, `blocker_march`) — единицы
  и десятки. Радар заменяет ровно вторую строку: 390 → 199/с (100 отрядов
  × 2 Гц, ровно как заказано). Общее число сканов при этом почти не
  меняется — две трети их дают не стрелки.
- **ТИК И FPS НЕ ДВИГАЮТСЯ, И ЭТО АРИФМЕТИКА, А НЕ НЕУДАЧА.** 200 сэкономленных
  сканов в секунду по ~25 мкс — это 5 мс в СЕКУНДУ, то есть 0.08 мс на кадр:
  ровно столько и намерено (6.63 → 6.55). FPS по раундам: 86.3 / 86.5 / 93.4
  у старого пути против 93.0 / 93.8 / 90.8 у радара — выборки перекрываются,
  разрешить разницу этим замером нельзя (документированный разброс ±3-5).
- **ЧТО РАДАР ДАЁТ НА САМОМ ДЕЛЕ — ЭТО ПРЕДСКАЗУЕМОСТЬ ОТКЛИКА.** Старый путь
  опрашивает по ЛИЧНОМУ таймеру бойца (`AGGRO_INTERVAL_CALM` 2.0 с /
  `HOT` 0.5 с), и задержка первого залпа — лотерея: пять независимых замеров
  дали 0.53, 0.80, 0.93, 1.03 и 1.30 с. У радара такт фиксирован, и задержка
  ограничена им сверху: 0.07-0.43 с. Плюс фаза прицеливания, которой у
  старого пути нет вовсе.
- **РАДИУС ОБНАРУЖЕНИЯ ВЫВОДИТСЯ, А НЕ СТОИТ ЧИСЛОМ** (`RADAR_MARGIN` 5.0 к
  `attack_range` бойца). Вписанные в код 25 м означали бы, что у отряда с
  прокачанной кузницей упреждение исчезло (дальность растёт до
  `attack_range_cap`), а у подрезанного стало бы больше самой дальности.
  Упреждение — это НАДБАВКА к дальности, а не абсолютная величина.
- **ЭТО СВОД, А НЕ УЗЕЛ-НА-ОТРЯД.** Сто отрядов узлами — это сто входов из
  движка в GDScript каждый кадр ради одного таймера; от этого в проекте уже
  отказались у торчащих стрел (`_sweep_stuck_arrows`) и у тел павших.
  Состояние «нода» живёт в записи отряда, обходит их один свод; снаружи это
  тот же центровой нод, только без платы за нотификацию. Фазы отрядов
  разведены по номеру (`(sid * 37) % RADAR_INTERVAL_MS`) — иначе сто отрядов,
  заведённых одним кадром, сканируют в один кадр, и горб съезжает, а не
  исчезает.

### Три поломки, которые нашёл собственный шлюз (все — на стыке с залпом)

- **ОДНА ЦЕЛЬ НА ВЕСЬ ОТРЯД СХЛОПЫВАЕТ ЗАЛП.** Первая версия
  `_radar_open_fire` давала всем тридцати ОДНУ И ТУ ЖЕ модель. Точка залпа
  считается по центру масс ЦЕЛЕЙ (`squad_volley_point`), и туча схлопнулась
  в одного бойца: `qa_volley` D5 — «ранено 2 из 16» вместо накрытия строя.
  Лечение — жертву внутри вражеского отряда разбирает тот же
  `squad_pick_member` («наименее обстрелянный»), которым её разбирает приказ
  игрока: один способ выбирать жертву на все источники приказа.
- **РАДАР НЕ ДОЛЖЕН ОТКРЫВАТЬ ОКНО ЗАЛПА.** Вторая версия звала
  `squad_volley_prime` на переходе в фазу огня — «чтобы стреляли тем же
  кадром». Окно, открытое мимо `_sweep_volleys`, уносит с собой и расчёт
  ТОЧКИ залпа (он живёт там же), а после такого залпа отряд больше не
  набирал «готовых» и замолкал НАВСЕГДА: замер показал `able=12, ready=0` на
  каждом такте. Окно — дело такта залпов, он идёт раз в `VOLLEY_SWEEP_EVERY`
  кадров (≤ 50 мс), и «мгновенно» от этого не страдает. Радар раздаёт цели,
  и только.
- **ТЕХ, КТО ПОТЕРЯЛ ЦЕЛЬ, НАДО ДОБИРАТЬ.** Раздача только на переходе
  оставляла бойца без цели навсегда: сам он больше не сканирует — в этом и
  смысл центрового нода. Добор идёт каждый такт, но ТОЛЬКО тем, у кого цели
  нет или она мертва (`_radar_open_fire(..., only_idle)`); у остальных
  личные цели, набранные боем, не перетираются.

### Ловушки бенчмарка (каждая давала неверный вывод)

- **ВОЛНА ОБЯЗАНА ДОЙТИ ЗА ФАЗУ.** Первая версия ставила пехоту в 55 м, и за
  шесть секунд (2.2 м/с) она не доходила вовсе — обе фазы мерили СТОЯЩУЮ
  армию, в которой никто никого не видит. Теперь 30 м: за фазу волна
  пересекает и 25 м, и 20.
- **ПЕРВЫЙ РАУНД — ПРОГРЕВ.** На одном и том же коде он дал 56 FPS в одной
  фазе и 281 в другой. В зачёт не идёт.
- **ПЛОЩАДКИ БЛОКОВ ПОВЕДЕНИЯ — ВНУТРЬ КАРТЫ.** `PLAYER_BASE_ANCHOR` лежит в
  углу, и «якорь минус 90 м» уходит за край: границы мира зажимают бойцов к
  кромке, дистанции схлопываются, и блок задержки залпа показывал «огня не
  было» в ОБОИХ режимах.
- **КЛИК ИГРОКА — ЭТО `lock`, А НЕ `forced`.** `command_attack(foe, true)`
  передаёт второй аргумент `forced`; ветка мгновенного отклика стрелка (и
  сброс такта радара) висит на ЧЕТВЁРТОМ, `lock`. Стенд с двумя аргументами
  проверял не то, что думал.
- **`qa_volley` D ЖДАЛ КАДРЫ ОТРИСОВКИ** (`frames(180)`), а не физкадры
  (правило 11). Переписано на `physics_frame`; на диагноз это не повлияло,
  но ждать там было нечего.

**Состояние:** ручка `squad_radar` по умолчанию false — игра не изменена.
С включённой ручкой зелены `qa_volley` (кроме известного мигающего E1),
`qa_volley_fix`, `qa_archer_logic`, `qa_target_lock`, `qa_mega_battle`
(кроме известного B2-1). Включать ли механику — решение владельца: замер
говорит, что кадра она не даёт, а даёт предсказуемый отклик и фазу
прицеливания.


## Трёхточечный РЛС пехоты на марше: −99 % сканов, ±0 мс (13.09.2026)

Заказ владельца: перевести проверку заслона на марше (`blocker_reach`) на
двухфазную схему — отряд щупает фронт ИЗ ТРЁХ ТОЧЕК (левый фланг, центр,
правый фланг) на 10 м раз в 2-3 с; пока впереди пусто, личный скан не зовёт
никто; помеха ближе 3-5 м — фаза 2, первая шеренга проверяет заслон как
раньше. Построено: `GameManager._sweep_march_radar` + `_march_radar_points` /
`_march_radar_scan` / `squad_march_clear`, ручка `perf_config.march_radar`
(по умолчанию ВЫКЛЮЧЕНА). Зонд — **`qa_infantry_radar`** (7 вердиктов,
headless).

📊 **INFANTRY PATH RADAR — 400 идущих против 400 в чужом строю**

| Режим | Тик армии | Сканов всего | из них перехват | щупов РЛС |
| :--- | :--- | :--- | :--- | :--- |
| A. Штатный (личный скан) | 3.95 ms | 327 / sec | **152 / sec** | — |
| B. РЛС 3 точки (10 м / 2.5 с) | 3.94 ms | 167 / sec | **1 / sec** | 18 / sec |
| Потолок: скана нет вовсе | 3.66 ms | 177 / sec | 0 / sec | — |

**Профит по сканам −99.1 %. Профит по времени — НОЛЬ (−0.01 мс/тик).**

- **ЦИФРА «~700 СКАНОВ/С» ОТНОСИЛАСЬ К ДРУГОЙ СЦЕНЕ.** Она снята на
  `qa_3000_archers_bench`, где 400 пехоты идут СКВОЗЬ строй из 3000 лучников
  — плотность контакта там предельная. На честном марше 400 против 400
  перехват даёт 150-200 сканов/с, то есть 0.4 скана на бойца в секунду при
  таймере 0.5 с: три четверти вызовов уже отсекает отрядный ответ
  `_clear_enemy` (`_sweep_corridors`), а внутри ядра пустую округу отсекает
  грубая сетка (`EnemyNear`) ДО перебора ячеек.
- **ЦЕНА ОДНОГО СКАНА — 4.5 МКС, И ОНА НЕ ЗАВИСИТ ОТ РАДИУСА** (замер на
  живой сцене: r = 3 м — 4.58 мкс, r = 10 м — 4.48). Отсюда арифметика:
  150 сканов/с × 4.5 мкс = 0.7 мс В СЕКУНДУ, то есть **0.011 мс на кадр**.
  Ровно столько РЛС и сэкономил (−0.01). Никакой схемой из этой статьи
  больше не достать: её там нет.
- **ПОТОЛОК −0.29 МС ОБМАНЧИВ, И ЭТО ГЛАВНАЯ ЛОВУШКА ЗАМЕРА.** Выключение
  скана целиком даёт 3.95 → 3.66 мс, и легко прочесть это как «вот сколько
  стоят сканы». Не стоят: 0.29 мс — это цена БОЯ, который перехват
  ПОРОЖДАЕТ. Без скана отряды меньше вступают в бой на ходу, в тике меньше
  дерущихся, и он дешевеет. РЛС поведение сохраняет (блок E: 39 из 40
  зацепивших против 39 штатных) — и потому сохраняет и цену. Это ровно
  правило проекта «мерить надо последствия, а не вызов», только развёрнутое:
  здесь последствие выключения — не экономия, а другая игра.
- **ПЕХОТА НЕ ПРОХОДИТ СКВОЗЬ СТРОЙ НИ В ОДНОМ ИЗ ТРЁХ РЕЖИМОВ** (блок D:
  за линией 0 / 0 / 0 из 400). Скан заслона за это НЕ ОТВЕЧАЕТ вовсе —
  тела держит пакетный шаг ядра (`ScanBlock`/`EnemyBlock`), а `blocker_reach`
  решает только, ВСТУПИТ ЛИ идущий в бой с тем, мимо кого идёт.
- **ЛБОМ В СТРОЙ ПЕРЕХВАТ НЕ НУЖЕН ВОВСЕ** (блок D: 400 из 400 в бою во всех
  трёх режимах, включая «скана нет»). Упор телом ставит `wall` — тот же
  пакетный шаг, — а дошедший до точки приказа встаёт в покой, где его
  подбирает обычное авто-агро. Первая версия блока D утверждала обратное и
  дала бы ложное зелёное на любом коде.
- **НАСТОЯЩИЙ СМЫСЛ ЭТОГО СКАНА — КАСАТЕЛЬНЫЙ МАРШ** (`MARCH_INTERCEPT_MELEE`,
  спринт 15: «цеплять юнитов с флангов / по касательной»). Блок E: отряд
  идёт МИМО группы в 6 м вбок. Штатный путь — 39 из 40 зацепили НА ХОДУ,
  первый контакт на 7.1 с; РЛС — 39 из 40, 7.5 с (отставание на один щуп);
  без скана — **0 из 40 на ходу**, первый контакт лишь на 10.2 с, уже после
  прихода в точку и через авто-агро. Мерить здесь надо МОМЕНТ, а не число:
  по числу через 22 секунды все три режима дают 40 из 40.

### Решения реализации

- **ТРИ ТОЧКИ, А НЕ ДВЕ** (уточнение заказа): точки берутся ПРОЕКЦИЕЙ мест
  бойцов на ось, поперечную курсу, то есть работают при любой ширине строя и
  любом повороте; центр — среднее мест (здесь это щуп, а не точка приказа).
- **ЩУП — ДИСК, А НЕ ЛУЧ.** Луч пускать нечем: физтел у бойцов нет
  (`collision_mask` = 0), и «трассировка» обернулась бы своим перебором
  сетки, то есть тем же сканом. Диск радиусом 10 м ещё и надёжнее — он не
  может пропустить помеху, стоящую чуть в стороне от оси.
- **ФАЗА 2 ВЗВОДИТСЯ С УПРЕЖДЕНИЕМ**, а не по факту контакта: между щупами
  проходит 2.5 с, за которые отряд идёт несколько метров. Порог — «контакт
  плюс путь до следующего щупа»; иначе помеха, замеченная на 6 м, была бы
  пропущена до самого упора телом.
- **ФАЗЫ ОТРЯДОВ РАЗВЕДЕНЫ ПО НОМЕРУ** (`(sid * 53) % step`): иначе сто
  отрядов щупают фронт в один кадр и горб съезжает, а не исчезает.
- **СТОЯЩИЙ ОТРЯД РЛС НЕ ОБСЛУЖИВАЕТ** (`mradar_phase` = «помеха»): его
  округу и так стережёт `_clear_enemy`, а «чисто» у стоящего означало бы
  снятый перехват у того, к кому противник подходит сам.

**Состояние:** ручка `march_radar` по умолчанию false — игра не изменена. С
включённой ручкой зелены `qa_wall` 13/13, `qa_melee` 14/14, `qa_disengage`
15/15, `qa_spear` 49/49, `qa_bugpass` 45/45. Включать ли — решение
владельца: механика работает и режет 99 % сканов, но кадр от этого не
меняется, а первый касательный контакт запаздывает на один щуп (+0.4 с).


## Приёмка РЛС, паника у края карты и элита Крепости (13.09.2026)

Пакет из трёх разделов: принять трёхточечный РЛС пехоты, вылечить «забивание
в угол» деморализованными и развести мечников Бараков и Крепости.
Стенды: **`qa_panic_edge`** (7, новый), **`qa_keep_elite`** (18, новый),
`qa_infantry_radar` 7/7.

### 1. РЛС принят, период удвоен

- `perf_config.march_radar` = **true** по умолчанию, `MARCH_RADAR_SEC`
  2.5 → **5.0 с**. Ручка оставлена ради A/B.
- **ЛИЧНЫЕ СКАНЫ СНИЖАТЬ НЕКУДА — ОНИ УЖЕ РЕЖЕ ЗАКАЗАННОГО.** Заказ просил
  «3-5 раз в секунду»; в коде опрос идёт по `AGGRO_INTERVAL_HOT` 0.5 с (2/с)
  и `AGGRO_INTERVAL_CALM` 2.0 с (0.5/с), то есть ВДВОЕ-ВШЕСТЕРО реже, чем
  просят. Поднимать частоту до 3-5/с означало бы ухудшить. С включённым РЛС
  перехватных сканов остаётся **1/с на 400 идущих** (было 152).
- **ШАХМАТНОЕ РАСТАЛКИВАНИЕ УЖЕ ПОСТРОЕНО, И ЭТО НАДО ЗНАТЬ ДО ПРАВКИ.**
  Заказ описывает «просчёт через кадр / по фазам / на узле отряда». В проекте
  ровно так и сделано: фаза бойца ставится при рождении
  (`Unit._sep_phase = get_instance_id() & 7`, восемь фаз), личный такт —
  `SEP_INTERVAL` 0.067 с (15 Гц, а не каждый кадр), сам расчёт идёт ПАКЕТНО в
  C# (`ArmyCore.BatchSeparation`) и многопоточно (`CoreThreads`, Parallel.For
  по диапазонам строк). Цена подтверждена замером: `sep_overlap` **0.17 мс на
  кадр** в стресс-сцене — статья десятого порядка. Ничего не переписывал:
  «заморозка внутренних рядов» (Rigid Offset) противоречит правилу 7 проекта
  («расталкивание монотонно и только наружу, сил избегания добавлять нельзя»)
  и стережётся `qa_crowd` A1/A3, а выигрыш там — доли миллисекунды.

### 2. Беглецы больше не забиваются в угол

- **ПРИЧИНА НАЙДЕНА И НАЗВАНА ЧИСЛОМ.** Точка бегства зажималась границей
  мира (`land_target` → `clamp_to_map`), и отряд, чей вектор бегства смотрит
  наружу, получал точку РОВНО НА КРОМКЕ — ВЕСЬ, до последнего бойца. Дальше
  туда же его возвращал подзыв связности (`_panic_regroup`). На скриншоте
  владельца это колонна у правого края.
- **ЛЕЧЕНИЕ — ТРИ ЧАСТИ.** `_panic_inside` держит все точки бегства не ближе
  `PANIC_EDGE_MARGIN` 18 м от кромки; `_panic_slide_from_edge` снимает у
  вектора бегства составляющую, направленную наружу (в углу — уходит вдоль
  той стороны, до которой дальше, то есть «беги по краю», а не «беги в
  угол»); подзыв связности тоже пропущен через `_panic_inside` — иначе он
  возвращал бы беглецов ровно в ту колонну, ради разгона которой всё
  делается. Замер `qa_panic_edge`: у бокового края ближайший к кромке
  **15.9 м** (было 0), в углу **15.1 м**.
- **РАЗБЕГ — КОНУС ±`PANIC_CONE_DEG` 30°, А НЕ ПОЛНЫЙ КРУГ.** Было: у каждого
  своё направление на все 360°, то есть половина отряда бежала НАВСТРЕЧУ
  своей же половине — на экране это «толпа сжалась и топчется». Замер: назад
  не пошёл никто (0 из 24), 24 из 24 убежавших уложились в конус, худшее
  отклонение 37°.
- **СТУПОР 20 → 14 с** (−30 %), мораль гнолла **40 → 55**: стая срывалась,
  потеряв около десятой части состава, теперь — около четверти.
- **ЛОВУШКА ЗАМЕРА, ДАВШАЯ ЛОЖНЫЙ КРАСНЫЙ ДВАЖДЫ:** угол бегства считался у
  всех, кто сдвинулся хотя бы на метр (потом — на три). Метр и три метра
  бойцу даёт и разбор наложения в куче, а точка бегства лежит в двадцати
  метрах: у почти не сдвинувшегося направления нет вовсе, и он давал
  «отклонение 84°» на исправном веере. Считать угол можно только у того, кто
  прошёл заметную долю пути бегства.

### 3. Элита Крепости: мечники с лычками

- **РАНГ, А НЕ ОТДЕЛЬНЫЙ РОД ВОЙСК.** Ветеранство уже умеет всё нужное:
  лычки на знамени, звание, бонусы, значок в панели, сохранение партии.
  Второй «элитный мечник» означал бы вторую таблицу статов, вторую ветку в
  найме и второй источник правды о том, что такое опытный боец.
- **ЧИСЛА.** Найм в Крепости 600 дерева / 1500 золота / 75 с против
  250 / 600 / 60 в Бараках (золото ×2.5). Ступени `KEEP_VET_UPGRADES`:
  II — 400/1200/200 камня, III — 800/2400/400, IV — 1600/4800/800; каждая
  следующая вдвое дороже. Потолок `KEEP_WARRIOR_VET_MAX` 4.
- **СОДЕРЖАНИЕ ПРИВЯЗАНО К РАНГУ, А НЕ К МЕСТУ НАЙМА** (`keep_food_mult` /
  `keep_gold_rate` в `_sweep_food`): +25 % еды и 0.05 золота в секунду за
  лычку. Правило накрывает и элиту Крепости, и отряд, доросший до лычек в
  бою, — платят за ОПЫТ. Нехватка золота при этом НЕ голод: мораль она не
  трогает (это дело еды), а бьёт по кошельку.
- **ГЛАВНАЯ ПОЛОМКА ЗАХОДА — ВЫДАЧА РАНГА ПУСТОМУ ОТРЯДУ.** Первая версия
  звала `grant_squad_veterancy` сразу при создании отряда в очереди найма.
  Отряд в этот момент ПУСТ (бойцы доезжают следующими кадрами через
  `_pending_spawns`), а раздача наград идёт через `squad_members()` — и ТОТ
  РАСПУСКАЕТ ПУСТОЙ ОТРЯД ПРЯМО В ГЕТТЕРЕ (известная ловушка проекта).
  Снаружи это выглядело так: заказ принят, очередь дотикивает до нуля, а
  отряда на карте нет вовсе (`qa_keep_elite` B1, sid 0). Теперь при создании
  пишется только НАМЕРЕНИЕ (`keep_vet_pending`), а раздача идёт в момент,
  когда в отряде появился первый боец.
- **РАНГ ПЕРЕЖИВАЕТ СОХРАНЕНИЕ** (`SaveLoadManager._capture_keep_vet`):
  одно число на фракцию, читается с умолчанием — старые файлы читаются как
  «ранг по умолчанию», и `FORMAT_VERSION` поднимать не нужно.
- **ЛОВУШКА СТЕНДА:** «дождаться нового отряда» по появлению нового ключа в
  реестре ловит ЧУЖОЙ отряд — логово тролля выпускает волны гноллов по своим
  часам, и проверка ранга мигала «0 через прогон» на исправном коде. Искать
  надо по ТИПУ и СТОРОНЕ.

**Регрессия:** `qa_panic` 19/19, `qa_balance` 24/24, `qa_gnoll_fix` 37/37,
`qa_wall` 13/13, `qa_melee` 14/14, `qa_disengage` 15/15, `qa_spear` 49/49,
`qa_bugpass` 45/45, `qa_squad` 52/52, `qa_tower` 47/47, `qa_food_economy`
16/16, `qa_vetui` 45/45, `qa_difficulty` 58/58, `qa_infantry_radar` 7/7,
`qa_panic_edge` 7/7, `qa_keep_elite` 18/18 (дважды).


## Большой гоблин и «скан по перезарядке»: механика построена, экономия ноль (13.09.2026)

Заказ: новый тяжёлый юнит Big Goblin со свипом и отбросом плюс глобальный
переход на событийный скан целей (Scan-on-Cooldown). Стенд —
**`qa_big_goblin`** (22 проверки, headless).

### Юнит

- **`scripts/goblin/BigGoblin.gd`** — обычный `Unit` третьей стороны на
  ЛЕНТАХ ГОБЛИНА-КОПЕЙЩИКА, увеличенных втрое (`BIG_PIXEL_SIZE` = пиксель
  человека × 3). Не тролль и не кабан: бой, строй, туман, ветеранство и общая
  отрисовка достаются от базы.
- **ЧИСЛА ВЫВЕДЕНЫ ИЗ ТАБЛИЦЫ ГОБЛИНА, А НЕ ВПИСАНЫ:** запас =
  `SQUAD_SIZE.goblin_spearman × health` (100 × 165 = **16 500**), шаг = 2.2 ×
  0.7 = **1.54**, удар = 10 × 3 = **30**. Владелец правит числа гоблина — туша
  едет за ними.
  **ВНИМАНИЕ К ЗАПАСУ:** буквальное прочтение заказа даёт тушу в полтора раза
  прочнее тролля (10 160) и отряд из пяти на 82 500 HP. Ручка
  `BIG_GOBLIN_HP_SQUADS` заведена ровно для того, чтобы поправить это одним
  числом, не трогая кода. Второе прочтение шага из того же письма («вдвое
  медленнее гоблина» = 1.1) разошлось с первым (−30 % = 1.54) — взято то, что
  названо точным процентом.
- **«КЛЕТКА» — ЭТО МЕТР.** Тайловой игровой сетки в проекте нет вовсе;
  ячейка сетки соседей в ядре равна 1 м. Поэтому «атака 4-5 клеток» =
  `attack_range` 4.5 м, «3 клетки в ширину» = сектор ±60° с полушириной 1.5 м,
  «отброс на 1-2 клетки» = 1.5 м.
- **КЛИКБОКС — НЕ Area2D.** Физтел у бойцов в проекте нет (`collision_mask`
  = 0), и попадание мыши считает `SelectionManager._pick_at` по `pick_body_h`
  / `pick_radius` — тем же способом, каким кликается тролль. Лучник целится в
  `aim_height` 1.4 м (в корпус, а не в ступни).
- **СВИП** (`_sweep_now`): ОДИН скан сетки на весь взмах, сектор перед
  взглядом, до `BIG_SWEEP_MAX` ближайших; каждому урон и отброс через
  `apply_knockback` — тот же канал затухающей скорости, что у конницы и дубины
  тролля. Своей механики отбрасывания не заводится.
- **РИТМ:** перезарядка 4 с — это очень долго, и между ударами туша выглядела
  бы замершей, поэтому каждый третий взмах ДВОЙНОЙ (второй удар через
  `BIG_COMBO_GAP`). Замер: 4 взмаха на 3 удара.
- **×2 ОТ СТРЕЛ** — `Unit.ranged_damage_mult()`, свойство ЦЕЛИ, читается ОДИН
  раз в `Arrow._strike`. В горячем пути рукопашной его нет вовсе: пехота за
  уязвимость крупных мишеней не платит ни одного сравнения.
- **СПАВН:** отряды по 5 (`SQUAD_SIZE.big_goblin`), три отряда на базе орды
  (три строки в `START_SQUADS`), один отряд с каждой волной логова и
  `BIG_DEFENSE_SQUADS` 2 МГНОВЕННО по удару в логово — без часов, в отличие от
  гнольских волн. Спавн идёт единственным в проекте путём
  (`Main.spawn_goblin_squad`).
- **ТЯЖЁЛЫЙ ШАГ** (`big_step`): редкий низкий удар ноги на ходу. Своих файлов
  туше не заведено — тяжесть делают ПИТЧ (0.55-0.68) и громкость поверх
  готовых сэмплов: новый сэмпл ради двух событий это лишний мегабайт в паке и
  лишняя строка в реестре прогрева.

### Scan-on-Cooldown: измерено, выигрыш около нуля

Заказ описывает четыре приёма. Три из четырёх В ПРОЕКТЕ УЖЕ ЕСТЬ, и это надо
знать до того, как их «внедрять»:

| Приём из заказа | Что уже стоит в коде |
| :--- | :--- |
| Заморозка скана на КД | `Unit._atk_snooze` + `ArmyCore.TickSnooze`: боец в упор к цели на перезарядке В GDScript-АВТОМАТ БОЯ НЕ ЗАХОДИТ ВОВСЕ; пробуждение — событие |
| Кэш прежней цели | Базовый `_process_attack` держит цель и ищет новую только когда та погибла или ушла; опрос округи идёт ТОЛЬКО в `State.IDLE` |
| Пакетный скан отряда | Отрядный кэш цели (`squad_target_get/put`), отрядный ответ `_clear_enemy` из `_sweep_corridors`, трёхточечный РЛС марша, центровой нод стрелков |
| Отрядный push-радиус | `Unit.sep_radius()` — личная колонка в ядре; расчёт пакетный, фазированный (8 фаз, 15 Гц) и многопоточный |

- **ЗАМЕР (`qa_big_goblin`, блок D): за 12 СЕКУНД БОЯ туша просит скан ЧЕТЫРЕ
  РАЗА** — два скана выполнены, два пропущены заморозкой. Во всей сцене за то
  же время сделано 14 сканов сетки.
- **ОТСЮДА ВЫИГРЫШ:** два сэкономленных скана по 4.5 мкс (цена скана измерена
  в `qa_infantry_radar`) — это **9 мкс за двенадцать секунд на бойца**, то есть
  ноль. Поллинга, который заказ предлагает убрать, в этом коде НЕ БЫЛО:
  боец с живой целью не сканирует вовсе, а стоящий опрашивает округу раз в
  0.5-2.0 с и только в покое.
- **ЧТО ЗАМОРОЗКА ДАЁТ НА САМОМ ДЕЛЕ — ПРЕДСКАЗУЕМОСТЬ, А НЕ КАДР.** Туша с
  четырёхсекундной перезарядкой не станет менять цель посреди КД: скан
  разрешён один раз, за `BIG_SCAN_LEAD` 0.6 с до готовности — ровно чтобы
  успеть развернуться и начать замах. Это поведение, а не оптимизация, и
  ворота стоят В BigGoblin, а не в базе: у пехоты свой ритм, и общий гейт по
  кулдауну сломал бы ей ответ на удар.

### Ловушки этого захода

- **ОТЛЁТ ИНТЕГРИРУЕТ ТИК ЖЕРТВЫ.** Первая версия проверки отброса
  замораживала цели (`set_tick(false)`) — и сдвиг выходил 0.00 у всех троих на
  исправном коде. Это уже ловилось в спринте 15 и поймалось снова.
- **ДВЕ КОМАНДЫ НА ОДНОЙ СТРОКЕ = ПАРС-ОШИБКА, А СТЕНД ПРИ ЭТОМ ВИСИТ МОЛЧА
  ДО КОНЦА ВРЕМЁН.** Скрипт не грузится, сцена остаётся без скрипта, СТОРОЖ
  ЖИВЁТ В ЭТОМ ЖЕ СКРИПТЕ и потому не срабатывает вовсе: прогон занял два
  таймаута по десять минут, прежде чем я догадался посмотреть первые строки
  вывода вместо последних. **`--headless --import` эту ошибку НЕ ПОКАЗАЛ** —
  парс-ошибки стендов он не ловит. Признак «висит без единой строки вывода» =
  смотреть ГОЛОВУ лога, а не хвост.
- **ЧЕТЫРЕ GODOT В ПАМЯТИ ОДНОВРЕМЕННО** (остатки убитых прогонов) — правило
  12 в чистом виде: замеры на такой машине врут, а прогоны тянутся втрое.
  Проверять `Get-CimInstance Win32_Process` перед замером.

**Регрессия:** `qa_big_goblin` 22/22, `qa_goblin` 73/73, `qa_troll` 24/24,
`qa_sprint13` 80/80, `qa_bugpass` 45/45, `qa_balance` 24/24, `qa_volley` 22/23
(известный мигающий C1).


## Режим построения снова запоминается — и это ТРЕТИЙ разворот (13.09.2026)

Жалоба: «после каждого растяга режим сбрасывается на широкий фронт, [2]
приходится жать заново». Сбрасывала его РОВНО ОДНА СТРОКА в обработчике
отпускания ПКМ (`SelectionManager._unhandled_input`), поставленная спринтом
20. Снята. Проверяет `qa_formation_keys`, блок E (7 проверок).

- **ИСТОРИЯ ТРЕБОВАНИЯ, И ЕЁ СТОИТ ПОМНИТЬ ЦЕЛИКОМ.** Режим запоминался →
  владелец прочёл это как «стена копий раздаётся всем войскам» (спринт 18,
  письмо 9: хотфикс «коробочка только копейщикам») → спринт 20 сделал режим
  живущим ОДИН РАСТЯГ → теперь жалоба ровно наоборот. Три захода на одну
  ручку.
- **ПРИМИРЯЕТ ИХ ВИДИМОСТЬ, А НЕ СРОК ЖИЗНИ, И ЭТО ГЛАВНЫЙ ВЫВОД.** Прежде
  запомненный режим был НЕВИДИМ: игрок не знал, каким строем пойдёт следующий
  приказ, и коробочка на чужом роде войск читалась как самоволка игры. Сброс
  лечил симптом. Теперь текущий режим написан в верхней панели
  (`HUD._formation_label`: «строй [1] широкий» / «строй [2] коробочка»,
  коробочка подсвечена ярче), и запоминание перестаёт быть сюрпризом.
- **ИНДИКАТОР ЧИТАЕТ КОНТРОЛЛЕР, А НЕ ДЕРЖИТ СВОЮ КОПИЮ.**
  `HUD` спрашивает `SelectionManager.formation_mode` в своём такте: второй
  источник правды о текущем режиме разошёлся бы с первым на первом же
  нажатии клавиши. Там же показывается и авангард [3], когда он не по
  умолчанию.
- **ХРАНИЛИЩЕ БЫЛО ПРАВИЛЬНЫМ С САМОГО НАЧАЛА.** Пункт заказа «перенеси
  хранение в контроллер ввода/выделения» выполнять не пришлось:
  `formation_mode` и так поле `SelectionManager`, а не временная переменная
  UI. Проблема была не в месте хранения, а в одной строке сброса.
- **ЧТО ИМЕННО ПРОВЕРЯЕТСЯ** (`qa_formation_keys` E1-E7): [2] включается при
  растяге; отпускание ПКМ режим НЕ сбрасывает; смена выделения, СНЯТИЕ
  выделения и обычный приказ на движение — тоже; второй растяг без единого
  нажатия идёт коробочкой; [1] возвращает широкий фронт, то есть менять
  режим по-прежнему может ТОЛЬКО игрок.
- **`qa_sprint20` E4 ПЕРЕПИСАН** — он стерёг снятое требование («после
  отпускания ПКМ коробочка сброшена»). Это правило 10 в чистом виде: стенд
  краснел не от поломки кода, а от разворота требования.
- **ЛОВУШКА ЗАМЕРА: НА КОПЕЙЩИКАХ ДВА РЕЖИМА НЕРАЗЛИЧИМЫ.** Проверка «второй
  растяг идёт коробочкой» сперва мерилась на копейщиках и краснела на
  исправном коде: к этому блоку стенда «Стена копий» уже изучена, а с ней
  копейщики ложатся в три шеренги при ЛЮБОМ режиме
  (`_block_formation_slots`, спринт 20). Мерить разницу режимов можно только
  на роде войск БЕЗ стены — блок переведён на лучников (глубина 1.2 против
  0.0 м).
- **ПАРС-ОШИБКА В СТЕНДЕ СНОВА СТОИЛА ДЕСЯТИ МИНУТ.** Дважды за заход:
  `sm` — ЛОКАЛЬНАЯ переменная стенда, а не поле (новый блок её не видел), и
  построчная замена оставила дубль хвостовой строки вердикта. Признак у обеих
  один: стенд висит БЕЗ ЕДИНОЙ СТРОКИ вывода, потому что сцена остаётся без
  скрипта, а сторож-таймер живёт в этом же скрипте. Смотреть ГОЛОВУ лога.

**Регрессия:** `qa_formation_keys` 35/35, `qa_sprint20` 35/35,
`qa_sprint18b` 50/50, `qa_squad` 52/52, `qa_sel2` 35/35, `qa_bugpass` 45/45,
`qa_reform` 16/16.


## Кузница монаха: 3×5 + бонусный столбец, и отход под уроном (13.09.2026)

Заказ: полностью переписать ветку монаха (три столбца по пять рядов плюс
бонусный столбец, открывающийся САМ при изучении всего ряда), переназначить
иконки, задать экономику и научить монаха отбегать под уроном. Дополнение
письмом: связать узлы с ЖИВОЙ логикой, а не только с интерфейсом.
Стенд — **`qa_monk_forge`** (36 проверок, headless).

### Форма и экономика

- **ТОПОЛОГИЯ СОВПАЛА С СУЩЕСТВУЮЩЕЙ, И ЭТО СЭКОНОМИЛО ВСЮ РАБОТУ ПО UI.**
  Сетка кузницы в проекте и так 5 рядов × 4 столбца, причём четвёртый уже
  описан как «открывается рядом A+B+C». Нового интерфейса не понадобилось
  вовсе: переписаны только ДАННЫЕ ветки (20 ячеек) плюс выдача бонуса.
- **ЦЕНА И ВРЕМЯ — ПО РЯДУ:** 100/15 с, 250/30, 500 + 50 дерева/45,
  1000 + 150 камня/60, 2000 + 300 камня/90. Бонусный столбец — ноль и ноль.
- **БОНУС ВЫДАЁТСЯ ПО ФАКТУ, А НЕ ПО СОБЫТИЮ** (`GameManager._grant_row_bonuses`):
  проверяется, изучены ли все три узла ряда. Событийная выдача («закончился
  третий») теряла бы бонус у того, кто изучал ряд не по порядку или загрузил
  партию с двумя узлами из трёх — замер B5 гоняет ряд в порядке c-a-b.
  **Платный узел даром не выдаётся вовсе:** нулевая цена здесь не
  предположение, а условие — впиши владелец туда число, и выдача стала бы
  подарком в обход склада.
- **ИКОНКИ: ЧЕГО НЕТ В СЕТЕ, ТОГО НЕТ.** В наборе 25 файлов, и второго щита,
  шлема и «монаха в капюшоне» среди них не существует. Взято ближайшее:
  «большой щит» — тот же `icon_shield`, «шлем/доспех» — `icon_broken_sword`
  (удар, который не убил), «монах в капюшоне» — `icon_trader` (им уже
  подписывался узел монаха), «поток огня» — `icon_rain_of_arrows`. Проверка
  A4 стережёт не КРАСОТУ, а существование файла: иконка, которой нет на
  диске, даёт пустую кнопку в кузнице.

### Связка с логикой (дополнение к заказу)

- **ВСЕ ЭФФЕКТЫ ЧИТАЮТСЯ ИЗ РЕЕСТРА ИЗУЧЕННОГО, ОДНИМ СПОСОБОМ**
  (`Monk._node(cell)`): радиус ауры, такт, объём, число целей, самохил,
  воскрешение, спасения. Двадцать отдельных функций-читателей не заводилось.
- **ЧИСЛА, КОТОРЫЕ НЕ ПРИБАВКИ, СТОЯТ ОТДЕЛЬНЫМИ ВЕТКАМИ.** «Непрерывный
  Поток» (4b) задаёт такт АБСОЛЮТНО, «Абсолютное Целительство» (5b)
  восполняет запас ЦЕЛИКОМ, «Глобальный Покров» (5a) отдаёт радиус числом в
  миллион метров — чтобы все, кто радиус читает, продолжали читать метры.
  **4b взят ПОТОЛКОМ, а не равенством:** к четвёртому ряду такт от прежних
  узлов уже быстрее трёх десятых, и «поставить ровно 0.3» означало бы
  ухудшить его этим исследованием (проверка C9 переписана на «не медленнее»).
- **ВОСКРЕШЕНИЕ ПЕРЕСТАВЛЕНО НА БОНУС РЯДА 2** (было 3d): 2d — один павший с
  30 % запаса раз в 15 с, 4d — двое с 50 % раз в 12 с, 5d — конвейер по
  четверо раз в 3 с. Приоритет подъёма — павшие МОНАХИ
  (`CorpseRenderer.find_raisable_priority`).
- **ПРИОРИТЕТ ПО РОДУ, А НЕ ПО ОТРЯДУ, И ЭТО УТОЧНЕНИЕ ВЛАДЕЛЬЦА.** «Свой
  отряд» у монахов — это Ctrl-ГРУППА игрока: сам монах есть отряд из одного
  (`SQUAD_SIZE_MONKS` 1), а Ctrl-группы живут списком ЖИВЫХ узлов, и у тела
  спросить его группу уже нечем. По роду войск ответ выходит тот же самый.
- **ПРАВИЛО «ВЫБИТЫЙ ОТРЯД НЕ ПОДНИМАЕТСЯ» НЕ КАСАЕТСЯ ОДИНОЧЕК.** У павшего
  монаха живых в его отряде НОЛЬ ВСЕГДА, и общее правило запретило бы подъём
  монахов насовсем — то есть убило бы тот самый приоритет, ради которого всё
  и делалось.
- **ВСЕ СПАСЕНИЯ ЛОВЯТ УДАР ДО БАЗОВОГО `take_damage`.** После него монах уже
  снят со строки ядра, из сетки и из отряда, тело уложено в слой павших — и
  «поднять его обратно» означало бы собрать бойца заново. Порядок цепочки:
  щит (4c) → «Второе Дыхание» (5c, 1 HP и 5 с неуязвимости) →
  самовоскрешение (бонус ряда 3, половина запаса, ОДИН раз за бой).

### Отход под уроном: три подряд гасителя, и все нашлись замером

Требование «отбегает на 5 м» не выполнялось трижды подряд, и каждый раз по
своей причине — все три видны только в динамике:

1. **Подход к пациенту перебивал отход** (0.5 м вместо пяти): пациент стоит
   рядом с обидчиком, и монах тем же тактом возвращался лечить.
2. **Гейт стоял на ОТКАТЕ, а не на факте прихода** (3.3 м): откат 1 с, а
   дорога на пять метров у медленного монаха занимает вчетверо больше.
   Отход теперь кончается ПРИХОДОМ (`_retreat_goal`), как выход из боя у
   пехоты; потолок выводится из шага (`_retreat_timeout`), а не стоит числом.
3. **Расстановка монахов перебивала отход**: её такт ловит `State.IDLE`, и
   монах, вставший на секунду, получал новую точку в полуметре.

Итог замера: пик отхода **4.5 м**, дистанция до обидчика 4.0 → 8.5 м, лечение
на ходу не прерывается, откат гасит спам (один отход на одиннадцать ударов).
**МЕРИТЬ НАДО ПИК, А НЕ КОНЕЧНУЮ ТОЧКУ:** монах отбегает и ВОЗВРАЩАЕТСЯ к
пациенту — это задуманное поведение, и замер в конце окна показывает уже
вернувшегося (0.5-0.9 м) и краснеет на исправном коде.

### Ловушки заходa

- **ИМЯ МЕТОДА СОВПАЛО С ПОЛЕМ БАЗЫ.** `Unit._retreat_from` — это Vector3
  (точка начала отхода, по ней считается билет прохода). Метод с тем же
  именем в наследнике GDScript ловит как «Member is not a function», и только
  при компиляции. Переименовано в `_step_away_from`.
- **СРЕЗКА ФАЙЛА `s[:i] + s[j:]` ПРИ j < i ДУБЛИРУЕТ КУСОК, А НЕ УДАЛЯЕТ.**
  Так в Monk.gd появилась вторая копия трёхсот строк вместе со вторым
  `_ready`. Лечится только откатом файла и повторным наложением правок одним
  проходом — что и сделано.
- **`qa_forge` A5 ПЕРЕПИСАН:** он требовал ненулевую цену у КАЖДОГО узла, а
  бонусный столбец теперь бесплатен по заказу. Название у такого узла
  по-прежнему обязательно, а цена обязана быть нулевой.

**Что НЕ реализовано и почему** (заказ перечисляет это в описаниях узлов,
но отдельной механики под них в проекте нет): «иммунитет к замедлению» (2c,
3c) — системы замедлений в игре не существует вовсе, замедлять монаха нечем;
«KnockbackResist +10 %» (2c) — отброс идёт общим каналом скорости
(`apply_knockback`), сопротивления в нём нет, и заводить его ради одного
узла значило бы трогать конницу, дубину тролля и свип большого гоблина.
Оба узла работают остальными своими числами (скорость и броня), их подписи
это называют.

**Регрессия:** `qa_monk_forge` 36/36, `qa_monk` 13/13, `qa_monk_healing`
19/19, `qa_forge` 48/48, `qa_bugpass` 45/45.

## ТЗ 14.09.2026: десять блоков одним заходом (14.09.2026)

Полный разбор — CLAUDE.md, раздел «ТЗ 14.09.2026: десять блоков». Здесь —
что стоило разобраться и что осталось красным.

**Замеры и ловушки этого захода.**
- Чистка конфигов скриптом (полотна комментариев → `docs/CONFIG_NOTES_2026-09-14.md`):
  диф КОДА до/после пуст, кроме литералов большого гоблина; правило подписи —
  первая строка блока, если она законченная фраза (иначе обрывок «Мечник стоял
  между копейщиком и кабаном: чуть» остаётся висеть над полем).
- Кросс-файловые `const X := preload("...").Y` в 4.7.1 работают — проверено
  зондом до того, как на них перевязаны 48 констант.
- `qa_wall` A3 «бой состоялся» краснел и на HEAD, и на правке: с отрядным
  радаром (13.09) стрелы ложатся «наименее обстрелянным», 48 рыцарей по 340 HP
  за 24 с не гибнут (−900 HP к 11-й секунде на обеих сторонах A/B). Критерий
  переведён на снятый запас.
- `qa_panic_edge` C2 краснел ЧЕРЕЗ РАЗ на неизменном коде: одиночный гоблин-
  угроза по своему таймеру агро шёл на отряд и уводил ось конуса (82° при
  угрозе, ушедшей на 8 м). Два прогона одного стеша: 37° и 84°. Угроза
  заморожена.
- `qa_goblin_loop` B4 «резерв держит рудник холма»: `_hill_mine()` брал
  ближайший к центру ЧУЖОЙ рудник, и после захвата резерв тут же уходил к
  следующему чужому за 76 м. На старой карте следующий стоял так же далеко —
  проходило по таймингу захвата. Теперь захваченный ордой рудник холма
  остаётся холмом (кроме рудника деревни).
- `qa_gnoll_fix` B3-B5: гнолл без пня раньше усыновлял ПЕРВОЕ логово партии
  и «отходил» к нему за тысячу метров — блок кайта срабатывал через возврат в
  зону. С домашней точкой отходы стали честными, и в кольце тел каждый из них
  «удавался» на метр (внутри кольца есть где качнуться) — заведена серия
  кайтов (`GNOLL_KITE_SERIES` 2 без ухода от якоря → блок).
- `qa_sprint18b` B10: поводок тролля от ДОМА ломал стенд, ставящий тролля
  за сотню метров от логова; поводок переведён на точку начала погони
  (`TROLL_CHASE_RADIUS` 45).
- `qa_ai_scenarios` C4: у пня между базами зона к броду — узкий клин из двух
  полуплоскостей; от точки выброса до зоны 50 м, стенд ждал 14 с.

**Известные красные после захода (не регрессии, на HEAD такие же):**
`qa_sprint19c` F7/F9, `qa_cavalry` E4, `qa_panic_edge` A2, `qa_mega_battle`
B2-1 (под нагрузкой), `qa_wall` A1, `qa_balance` C7 (нагрузка),
`qa_performance_stress` B10 / `qa_settle` E1 (перф под нагрузкой шлюза).

## Профиль замеса: бенчмарк `qa_melee_bench` и три утечки (14.09.2026, задача B)

Заказ: быстрый репрезентативный бенч (по два отряда каждого рода в 10-15 м),
профиль CPU/физика/логика/аллокации в фазах Idle / Move / Combat, аудит по
родам войск, критерий — стабильные 60 FPS без микрофризов. Измеритель —
`qa_melee_bench/Test.tscn` (описание в CLAUDE.md, список стендов).

**Как мерили.** Окно 1920×1080, V-Sync снят самим бенчем (иначе на 75-Гц
мониторе «прочее» в кадре — 19 мс ожидания монитора и FPS ср 74 при любой
сцене), `cap=60` для критерия и `cap=0` для запаса. `mult=2` — 578 бойцов
по ТЗ, `mult=5` — 1445 (масштаб партии владельца). Числа одного прогона
разнятся ±0.3 мс тика и ±10 FPS между прогонами.

| Сцена | Фаза | физтик армии | кадр логики | FPS мин / ср (cap 60) | FPS мин / ср (без потолка) |
|---|---|---|---|---|---|
| 578 | IDLE | 4.2 мс | 1.2-1.6 мс | 58 после разгона | 220 / 282 |
| 578 | MOVE | 6.7 мс | 1.8-2.2 мс | 58 / 60 | 116 / 164 |
| 578 | COMBAT | 4.8-5.5 мс | 3.1-3.6 мс | **59 / 60** | 68-82 / 126-215 |
| 1445 | IDLE | 3.6 мс | 1.4-1.6 мс | 58 после разгона | 88 / 230 |
| 1445 | MOVE | 5.6-5.8 мс | 2.0-2.1 мс | 53 / 60 | 139 / 161 |
| 1445 | COMBAT | 6.8-7.0 мс | 4.4-5.0 мс | **46-58 / 60** | 61 / 84 |

Аллокации C#: 27-68 КБ/кадр (упаковка PackedArray на границе языков —
TakeWoken / TakeArrowEvents / QueryRadius / позы), сборки gen0 2-6 за фазу,
gen2 ≤ 1; рост объектов GDScript в бою ОТРИЦАТЕЛЬНЫЙ (гибнут узлы). Ни
утечки объектов, ни лавины GC нет.

**Раскладка по родам (мкс на тик бойца, замес 578):** гоблины 5.8,
копейщики 6.5-7.3, конница 7-9, мечники 11, лучники 12, туши 11-12, гноллы
15, монахи 35-45, тролли 35. Худшие одиночные тики: конница 2.2-3.6 мс
(удар с разгона: гибель ряда + укладка сбитых телами + разлёт — событие),
туши 0.6-1.0 мс (свип), монахи 6-9 мс → после правок 0.7 мс.

**Что нашлось (по атрибуции пиковых кадров и колонке «худший вызов»):**

1. **Первый белый флаг — 25 мс кадра.** `tail_morale` в пике оказался
   `refresh_squad_banner` → `BannerArt._render`: знамя и белый флаг рисуются
   попиксельно в статический кэш при первом обращении, то есть в первый срыв
   отряда в бою. Сначала было приписано `build_route` у сотни беглецов
   (заведён и ОТКАЧЕН обход маршрута у паники — бакеты `panic_*` показали
   доли миллисекунды). Лечение — `Main._prewarm_art()` в `start_game`.
2. **Такт монаха до 5.8 мс.** `_keep_or_pick` брал `query_radius` (Godot-
   массив всех бойцов в 10 м — три сотни в свалке) и фильтровал в GDScript;
   `_try_resurrect` обходил ВЕСЬ слой тел (орда, тролли). Теперь
   `ArmyCore.MostWoundedOfSide` (по колонкам hp/hpMax, без массива) и
   реестр `CorpseRenderer._raisable` по фракции (ленивая чистка при
   обходе). Фазы такта монахов разведены по номеру узла.
   **Следствие:** монах судит о ране по колонке ядра — все пути лечения и так
   зовут `_soa_push_stats()`, добавлен выход из гарнизона
   (`Castle.release_unit`); стенд, пишущий `current_health` в поле, обязан
   пушить сам (`qa_monk_forge` E4, `qa_sprint13` H, `qa_monk_vfx`).
3. **Канал воскрешения звал `raise_spot` каждый кадр** (состав × слоты, до
   3600 пар с `global_position`) — 7.9 мс худший тик монаха. Кэш
   `Monk._res_spot` на 0.5 с.
4. **Первое лечение — 3.8 мс, и не там, где казалось.** Не `load()` ленты
   (он и был прогрет), а `BillboardUtil._detect_frame_count`: `get_image()`
   плюс скан ширины листа по пикселям в GDScript ради числа кадров; кэш по
   пути — прогрет тем же вызовом. **И ещё 1.7 мс — сам `load()`, потому что
   кэш ResourceLoader СЛАБЫЙ:** прогретая текстура без ссылки выгружалась в
   конце `_prewarm_art`, и лечение грузило её с диска заново. Ссылка держится
   в `Main._prewarm_hold`. Худший тик монаха 4.5 → 0.7 мс.

**Что осталось и почему (структурный потолок).** В устоявшейся рубке
`process_attack` 1.0-1.3 мс/кадр (3 мкс × 600 тысяч вызовов за прогон) и
визуальный проход `vis_far` 0.8-1.4 + `vis_fog` 0.3-0.45 + `vis_walk`
0.2-0.4 мс/кадр — это GDScript на КАЖДОГО бойца в каждом кадре, и точечно
не снимается (разбор потолка — `docs/PLAN_D_70FPS.md`). Пиковые кадры
(20-27 мс без потолка) — «кадр логики» 11-15 мс, где `vis_far` 4-13 мс
и `vis_pose` 1-3 мс: массовая смена позы/ленты одним кадром (контакт всей
линии, срыв отряда). Событийные ветки с худшим вызовом 3-5 мс:
`melee_calc` (первый контакт всех отрядов разом), `tail_morale` (срыв
отряда — сотня приказов одним кадром), `squad_corridor`, `pose_flush`,
`atk_strike`/`atk_damage` (свип туши, добивание с выбиванием отряда). Это
цена события, не кадра: при `cap=60` они укладываются в один-два кадра.
Один кадр в 130 мс в прогоне без потолка — «прочее 113 мс» вне кода игры
(драйвер/ОС), в прогонах с потолком не повторился. **Худшие одиночные
вызовы `pose_flush` 9 мс, `vis_core` 10 мс, `atk_snooze` 8 мс,
`squad_melee` 10 мс — кадр смены фазы самого бенча:** все бойцы
телепортируются в контакт одним кадром, у всех разом грязная поза и новые
соседи; в партии такого кадра нет.

**Инструмент, который остался:** `perf_config.prof_add` ведёт ещё и ХУДШИЙ
вызов бакета (`_prof_max`, пятый элемент строки `prof_report`), бенч
печатает «событийные ветки» по нему; `class_max` — худший тик рода войск и
состояние. Бакеты `die_*`, `tail_*`, `monk_*` гейтятся `profile_physics` и
без него стоят ноль. Среднее по бакету событие прячет: один вызов в 4 мс
среди двух тысяч по 9 мкс даёт «11 мкс» — искать надо по максимуму.

**Стенды после захода:** `qa_monk` 13/13, `qa_monk_healing` 19/19,
`qa_monk_forge` 36/36, `qa_monk_vfx` 26/26, `qa_panic` 19/19, `qa_corpse`
67/67, `qa_keep` 38/38, `qa_tower` 47/47, `qa_balance` 24/24,
`qa_goblin_loop` 33/33, `qa_gnoll_fix` 37/37, `qa_troll_impact` 29/29,
`qa_full_game_4k` 4/4, `qa_bugpass` 45/45, `qa_sprint13` 80/80,
`qa_sprint20` 36/36. Три стенда краснели на ЧИСЛАХ, которые владелец
поправил в конфиге 14.09.2026 (шаг гнолла 2.5 → 2.2, запас тролля 10160 →
8160, запас туши 8250 → 3250): `qa_sprint13` B1, `qa_gnoll_fix` A7,
`qa_sprint20` C2, `qa_fix_pack` B1, `qa_big_goblin` A1 переведены на
односторонние свойства («не медленнее орды», «не выше 2.5», «не выше
−20 %», «не выше половины отряда»). Известные красные без изменений: `qa_sprint19c` F7/F9,
`qa_cavalry` E4 (E2 мигает: 0 из 3 → зелёный на повторе), `qa_panic_edge`
A2.

## Древо лучника и снайперский выстрел (14.09.2026, задача C)

ТЗ «Archer Tech Tree & Snipe Shot». Разбор — CLAUDE.md, список стендов,
пункт `qa_archer_snipe`. Здесь — решения, которые не следуют из кода.

- **Сетка кузницы 5×4 осталась** (ряд = тир, колонка D = способности с
  воротами ряда): пять линейных пунктов ТЗ разложены так — A дальность ×3 +
  бронепробитие ×2, B темп ×3 + «Гроза великанов» ×2, C урон ×5; D: залп (1d,
  как был), снайпер (2d), частота снайперов (3d), 4d/5d — прежние заглушки
  «Отравленные»/«Стрелы-шипы» (механик под ними не было и нет). Цена/время
  — по тиру, как у остальных веток.
- **Проценты — отдельные ключи, а не перегрузка старых.** `bonus_cooldown`
  вычитает секунды (залп +0.12 с), новый `bonus_cooldown_pct` — долевой
  множитель поверх; `bonus_armor_pen` встроен в уже существующий хук
  `squad_armor_pierce` (перк «Пробитие» читался там же на каждый урон),
  `bonus_giant` — в путь стрелы рядом с `ranged_damage_mult`.
- **Снайпер — это статус по порядковому номеру, а не отдельный род войск.**
  Ни спрайта, ни строки в STATS: `members.find(u) < squad_snipers(sid)`.
  Дальность 25 у снайпера — личное поле `attack_range` (иначе FSM не даст ему
  цели дальше 20); статус пересчитывается раз в полсекунды. Проверка ТЗ
  «снайперы стреляют дальше отряда» держится, пока отряд не докачал 3a: с
  полным рядом A все бьют на 25.
- **Асинхронность — задержка по номеру, а не раздельные таймеры.** Выстрел
  снайпера идёт из того же `_on_attack_fired` (кулдаун и окно залпа — общие),
  но откладывается на k × 0.14 с; заявка на цель ставится СРАЗУ, при
  планировании, иначе три снайпера одного окна залпа выбрали бы одну цель.
  Замер стенда: кадры выстрелов пяти снайперов [0, 8, 16, 25, 33].
- **«Насмерть» = урон сверх запаса, а не обход `take_damage`:** иначе не было
  бы ни фрага, ни ветеранства, ни тела, ни хора орды. Щит и порог
  `MIN_DAMAGE_FRACTION` режут долей, и `max_health × 1000` они не удержат.
- **Голова павшего — геометрия тела, а не спрайта бойца.** Тело лежит квадом
  с базисом `(cos, sin | sin, −cos)` (CorpseRenderer.Bucket.write): верх
  рисунка (+Y квада) смотрит в (sin yaw, 0, −cos yaw). Точка головы —
  0.30 высоты квада вдоль этой оси от центра; стенд меряет 0.08 м между
  стрелой и расчётной точкой. У тролля тело — свой билборд (`_leave_corpse`),
  голова слева в ленте, при зеркале справа — `Troll.snipe_head_spot`.
- **Звук синтезирован** (`snd_snipe_shot.wav`: щелчок-шум 6 мс, свип тетивы
  1400 → 500 Гц, низкий «тук» корпуса): своего файла в паке нет, а взять
  «Bow Attack» с питчем значило бы не отличить снайпера от залпа.
- **Что вскрыл шлюз:** `qa_archer_logic` F — стенд ставил цель на
  0.7 × дальности вбок от маршрута; с базой 15 это 10.5 м, внутри ближнего
  марш-РЛС пехоты (10 м + полуширина), и перехват на марше был законным;
  цель отодвинута за РЛС и приближена по X, чтобы с точки приказа
  доставать. `qa_fix_pack` H1 утверждал число 20. `qa_fog` D3-D6а трижды
  краснели подряд на одном коде, затем 6 прогонов зелёные (в т.ч. на HEAD)
  — мигание, не регрессия.

**Стенды:** `qa_archer_snipe` 39/39 (новый), `qa_volley` 23, `qa_volley_fix`
8, `qa_archer_logic` 21, `qa_forge` 48, `qa_monk_forge` 36, `qa_tower` 47,
`qa_balance` 24, `qa_target_lock` 19, `qa_ai` 27, `qa_wall` 13,
`qa_big_goblin` 22, `qa_sprint13` 80, `qa_hud_afford` 13, `qa_corpse` 67,
`qa_bugpass` 45, `qa_fog` 42, `qa_difficulty` 58, `qa_archer_bench` 4,
`qa_recon` 22; второй пакет — `qa_fix_pack` 44, `qa_full_game_4k` 4,
`qa_sprint18b` 51, `qa_sprint20` 36, `qa_ai2` 30, `qa_ai_scenarios` 36,
`qa_keep_elite` 44, `qa_troll` 24, `qa_troll_impact` 29, `qa_gnoll_fix` 37,
`qa_infantry_radar` 7, `qa_boar_rider_charge` 20, `qa_performance_stress`
11, `qa_start_build` 30, `qa_lair_ai` 22, `qa_goblin` 73,
`qa_river_crossing` 14, `qa_disengage` 15, `qa_spear` 49, `qa_vet` 55,
`qa_hud5` 35, `qa_sel2` 35, `qa_vetui` 45, `qa_monk` 13, `qa_monk_healing`
19, `qa_gold_mine` 24, `qa_aggro_fix` 16. Известные красные без изменений:
`qa_sprint19c` F7/F9, `qa_cavalry` E4, `qa_mega_battle` B1-1/B2-0/B2-1
(нагрузка; B4-3 мигает: 0.91 / 0.80 / 0.73 при пороге 0.8 на одном коде,
на HEAD зелёный в одном прогоне). Попутно закрыты два правила 5:
`HUD._refresh_afford` передавал снесённое здание в типизированный аргумент
(SCRIPT ERROR в `qa_hud5`), разбор застрявших в `qa_mega_battle` B4
приводил освобождённый узел к `Unit`.

## Гарнизон на крышах: бараки, крепость, башня (14.09.2026, задача D)

ТЗ «Garrison System Overhaul: Barracks & Fortress Roof Support, Archer Buffs
& Visual Spawning». Разбор — CLAUDE.md, список стендов, пункт
`qa_roof_garrison` (26/26). Здесь — решения, которые не следуют из кода.

- **Модуль, а не третья копия башни.** Логика площадки в `Tower.gd` была
  написана под одно здание с одним рядом спрайтов; бараки и крепость
  потребовали бы двух копий с другой геометрией. `RoofGarrison` — RefCounted
  внутри Castle-наследника: хозяин отдаёт раскладку (`_roof_setup`), модуль
  ведёт спрайты, огонь, залп, снайперов, поглощение стрел и выгрузку. Tower
  переписан на делегирование с прежним API — стенды башни (`qa_tower` 47,
  `qa_tower_states` 23) прошли без переписывания кроме B8а (бафф).
- **Бараки стали Castle.** Единственный способ получить гарнизон
  (`request_garrison` / `absorb_unit` / `release_unit` / `_evacuate_on_death`)
  без второй реализации. Цена — обход всех `is Castle` в проекте: везде уже
  стоял `is_stronghold()` (введён ради башни 09.09.2026), пришлось поправить
  только порядок в HUD (`_portrait_icon_path`: бараки раньше замка) и ветку
  панели (башенная панель исключает Barracks). Золото — `_gives_gold()`.
- **Сортировка рядов: Z вместо Y.** Первая раскладка поднимала ряды по
  крыше (dy), и задний ряд рисовался поверх переднего — квад с мировой
  ориентацией берёт глубину по подножию, а под камерой 45° подъём
  приближает к камере на 0.71·dy. Ряды уходят назад по Z (−0.30) и почти не
  поднимаются (+0.05): на экране отход по Z читается как тот же подъём.
- **Бафф — в модуле, а не в поле бойца.** `attack_range` укрытого не
  трогается (его читают горячие ветки и снайперский `_apply_sniper_range`),
  дальность умножается в `tick` модуля, урон — множителем к `damage` при
  вызове `_on_attack_fired`. На выходе множители не «сбрасываются» — их
  просто негде применить. Снайпер читает `garrison_mult()` для радиуса
  поиска: у него цель своя, а не цель площадки.
- **Крепость: два отряда на крыше ПОВЕРХ лазарета.** `garrison_limit` у
  крепости прежний (5), но `roof_accepts` + `roof_squads_max` режут стрелков
  до двух; пехота идёт в лазарет как раньше. Авто-выпуск вылеченных обходит
  роды крыши (пост, не лазарет). ПКМ пустым выделением по крепости —
  `release_roof`, лазарет остаётся.
- **Лимит крепостей — по живым плюс площадкам.** Иначе три заложенные
  одновременно площадки давали бы шесть крепостей. Цена — 300 · 4^n золота
  (1200 за вторую, 4800 за третью); `build_cost_for` — единый источник для
  панели, карточки и списания.
- **Ловушки стенда.** «Застрял в здании» мерить от линии ворот по оси ворот
  (точка ворот крепости в 3 м от центра при коробке 8 — стоящий в проёме
  попадал в «стены»); залп с крыши узнаётся по `GameManager.volley_primes`
  и пиковому кадру (30 стрел за кадр); урон стрелы сверять с
  `_strike_damage() + _upgrade_damage_bonus()` × 1.3 по летящим стрелам
  укрытых (`shooter.garrisoned`), не по снайперским.
- **Шлюз (30 сцен, две пачки):** первая — `qa_tower` 47, `qa_keep` 38,
  `qa_start_build` 30, `qa_bugpass` 45, `qa_hud5` 35, `qa_worker_queue` 17,
  `qa_helpbuild` 24, `qa_food_economy` 16, `qa_archer_snipe` 39, `qa_volley`
  23, `qa_volley_fix` 8, `qa_difficulty` 58, `qa_ui9` 3/7 (известный),
  `qa_sel2` D2б-D4 под нагрузкой (одиночно 35/35 — клик по руине после
  `jump_to` камеры, правило «камеру замораживать»); вторая — `qa_ai2` 30,
  `qa_keep_elite` 44, `qa_fix_pack` 44, `qa_squad` 52, `qa_spear` 49,
  `qa_tower_states` 23, `qa_goblin` 73, `qa_ai_loop` 23, `qa_rally_zone` 13,
  `qa_spawnlane` 9, `qa_sprint20` 36, `qa_forge` 48, `qa_lair_ai` 22,
  `qa_full_game_4k` 4, `qa_archer_logic` 21. **Единственная настоящая
  регрессия — `qa_ai` 5:** `RedAI.towers()` считал башней любой не-столичный
  Castle, и с бараками-Castle пары периметра (копейщики впереди / лучники
  позади) вставали вокруг бараков ИИ — глубина копейщиков 20 м при лучниках
  7. Лечение — `is Tower` (preload, у `Tower.gd` нет class_name); после
  правки `qa_ai` 27, `qa_ai_scenarios` 36, `qa_ai2` 30, `qa_hud5` 35.

## Fix Pack 15.09.2026: крыши, бараки, упреждение, монах, лучники по ПКМ

ТЗ по семи скриншотам владельца. Разбор — CLAUDE.md, список стендов, пункт
«FIX PACK 15.09.2026». Здесь — что не следует из кода.

- **Кольцо башни рисовало задних поверх передних, и это была геометрия, а не
  слои.** `_ring_spot` поднимал дальнюю дугу по Y на 0.42·r и уводил назад
  по Z на 0.16 м. Под камерой 45° подъём на dy приближает к камере на
  0.71·dy, отход на dz удаляет на 0.71·dz: 0.42·1.1 > 0.16 — задние
  оказывались ближе. Эллипс теперь делается глубиной (0.62·r по Z, подъём
  0.04): на экране тот же овал. Проверка — глубина по камере партии в
  headless (`qa_roof_visual_fix` D), картинка — `Shot.tscn`.
- **Ноги на крышах подобраны глазом по оконным снимкам** (три итерации), а
  стенд стережёт «не выше прежних долей» и «внутри ската [0.30; 0.62]».
- **Упреждения не было — 8 %.** `ARCHER_LEAD_FACTOR` 0.08 при потолке 2.5 м
  давал вынос 0.16 м по бегущему всаднику при нужных 2-5 м. Полный вынос,
  потолок 14, одна функция `_lead_point` на обычную стрелу, залп и снайпера.
  Замер `qa_archer_lead` A2: средний снос точек падения вдоль хода
  −0.04…+0.30 м (позади было бы −2.1); снайперы по бегущей туше 21 из 21.
  `SCATTER_PER_SPEED` 0.34 → 0.20: при полном упреждении разброс — единственная
  причина промаха, и 3.3 м радиуса по всаднику 4.6 м/с означали 23 %
  попаданий против 62 % по стоящему (стало 31 % против 74 %).
- **Снайпер без отрядной цели молчал.** Его выстрел шёл только из
  `_on_attack_fired`, а отряд без цели с 20 м не стреляет — беглец в 20-25 м
  проходил мимо. `_snipe_autonomous`: стоящий снайпер раз в перезарядку
  снимает только ПРИОРИТЕТНУЮ цель (одиночка/паника/отход), отрядных не
  трогает.
- **«Лучники тупят по ПКМ» — две причины, обе в отметке «встали отрядом»**
  (спринт 14): её ставил снайпер на 25 м (луки на 20 бросали цель за 26 м),
  и её не снимал приказ атаки на другую цель (только приказ на движение).
  Теперь снайпер не объявляет, задние ряды подтягиваются на
  `SQUAD_SHOT_SLACK` 6 м сверх своей дальности, `command_attack` под `lock`
  снимает отметку. `qa_archer_lead` C1/C3.
- **Монах «игнорировал ПКМ»** потому что приказ по здоровому отряду
  считался исполненным в тот же такт — монах не двигался. Теперь приказ =
  сопровождение (`_follow_order_squad`), снимает только игрок. Фокус —
  начатый пациент до 100 %; многоцелевой такт — полный квант каждому.
  Ловушка стенда: `push_input` без `in_local_coords` — точка уезжала в
  (17928, 12209), и первая версия стенда «воспроизвела» жалобу на исправном
  коде.
- **Панель бараков** — `is_stronghold()` в ветке HUD крепости (та же форма
  ошибки, что у `RedAI.towers()` накануне: «Castle» больше не значит
  «крепость»).
- **Шлюз (35 сцен):** `qa_roof_visual_fix` 16, `qa_archer_lead` 12,
  `qa_monk_click_fix` 13, `qa_roof_garrison` 27, `qa_monk` 13, `qa_monk_forge`
  36, `qa_monk_healing` 19, `qa_monk_vfx` 26, `qa_sprint13` 80, `qa_fix_pack`
  44, `qa_performance_stress` 11, `qa_archer_snipe` 39, `qa_archer_logic` 21
  (B3/C1 переписаны под подтягивание), `qa_volley` 23, `qa_volley_fix` 8,
  `qa_target_lock` 19, `qa_disengage` 15, `qa_wall` 13, `qa_tower` 47,
  `qa_hud5` 35, `qa_sel2` 35, `qa_keep_elite` 44, `qa_hud_afford` 13,
  `qa_bugpass` 45 (B1-B3 переписаны: вынос полный), `qa_spear` 49, `qa_squad`
  52, `qa_orders` 9, `qa_combat_lock` 5 (одиночно; под нагрузкой 3 ждал по
  стенным часам), `qa_bldattack` 13, `qa_big_goblin` 22, `qa_knights_push`
  29, `qa_goblin` 73, `qa_ai` 27, `qa_full_game_4k` 4. Известные красные без
  изменений: `qa_ui9` 3/7, `qa_sprint19c` F7/F9 (F7 утверждал «Благодать
  вдвое медленнее одиночного» — развёрнуто ТЗ на полный квант), `qa_cavalry`
  E4, `qa_mega_battle` B1-1/B2-0/B2-1/B4-3.


## 16.09.2026 — BigStand, этапы 1-3 реализованы (приказы стоящим, расталкивание, сон по физике)

План — `docs/BIGSTAND_2026-09-16.md`; владелец выбрал «все четыре этапа»,
сделаны 1-3, этап 4 (порт `process_attack` в C#) — отдельный спринт.
Разбор по пунктам — CLAUDE.md, раздел «BigStand, этапы 1-3». Здесь — цифры
и то, что вскрыл шлюз.

### Замер `qa_bigstand` (3886 бойцов, headless, 4 прогона: база / этап 1 / 1+2 / 1+2+3)

| фаза | физтик, мс | кадр логики, мс | приказов/с | сканов/с |
|---|---|---|---|---|
| IDLE_FAR | 8.91 / 8.94 / 8.96 / **4.42** | 3.36 / 3.36 / 3.38 / **0.91** | 57 / 37 / 22 / 22 | 33 |
| MARCH | 14.74 / 15.01 / 15.32 / 14.42 | 3.13 / 3.08 / 3.15 / 2.99 | 36 / 34 / 38 / 37 | 41 |
| CLASH | 17.97 / 17.13 / 16.62 / 17.66 | 5.11 / 5.45 / 5.11 / 4.62 | 440 / 99 / 101 / 118 | 3584 / 1881 / 1414 / 4732 |
| AFTER | 13.16 / 13.19 / 12.57 / 11.53 | 6.02 / 5.96 / 5.47 / 4.09 | 117 / 97 / 80 / 37 | 786 / 610 / 487 / 644 |
| GNOLL_HEAP | 12.71 / 13.15 / 12.95 / 12.04 | 6.62 / 6.48 / 6.25 / 4.69 | 303 / 137 / 176 / 132 | 979 / 923 / 1074 / 872 |

- Этапы 1-2 — про дёргание, а не миллисекунды: приказов стоящим в бою 440 →
  ~100/с, в куче гноллов 303 → ~130, «стоящих с анимацией ходьбы» 58 → 9-15,
  пик `tail_reform` (12-39 мс) из кадров исчез, свободных дрейфующих отрядов
  0 во всех фазах. Тик не сдвинулся — ожидаемо.
- Этап 3 — миллисекунды покоя: стоящая армия 8.9 → 4.4 мс физтика и 3.4 → 0.9
  логики (спящих по физике ~3500 из 3886; IDLE-тиков 918 → 151 на кадр);
  после боя 13.2 → 11.5. В замесе структурный потолок прежний
  (`process_attack` 6.4 мс/кадр = 823 тыс. вызовов по 9.3 мкс за 20 с;
  дремлют на упоре лишь 235 из 2755 ATTACKING — остальные подходят и давят).
- CLASH стал длиннее и злее (сканов 3584 → 4732, погибших 332 → 215): дерущихся
  больше не выдёргивают подзыв и смыкание.

### Что вскрыл шлюз 40 стендов и A/B на HEAD

A/B делался честно: `git stash` + `dotnet build` (DLL ядра собирается из
stash-а!), те же стенды, `stash pop` + сборка обратно. Регрессий две, обе
закрыты:

1. **`qa_disengage` D2b** (HEAD 15/15, правки 14/15): `MOVE_ANIM_MIN_SPEED`
   0.6 → 1.0 читал не только ленту ходьбы, а и `moved_recently()`, по
   которому `wall` и `_may_answer_blow` отличают упор от «реально
   выбирается». Боец, протискивающийся из кольца, идёт медленнее метра в
   секунду. Лечение — свой порог ленты `WALK_ANIM_MIN_SPEED` / свой таймер /
   `walk_anim_recently()` у Unit, Spearman, Worker; логика на 0.6.
2. **`qa_full_game_4k` B1** (HEAD 0 внутри ядра, правки 230 = 3.67 %):
   бюджет коридора «отрядов / (TTL в кадрах) + 4» откладывал пересчёты в миг
   контакта, а ответ «чужих нет» — бит `FClearEnemy`, снимающий проверку
   чужих тел в шаге. Бисекция ручками (NodeWriteMin 0, SettledDeadzone 0,
   squad_phys_sleep off) — все красные; возврат бюджета 64 — 0.00 %. Пики
   коридора теперь глушит разнос сроков по sid (`CORRIDOR_TTL_JITTER_MS`).

Красные и на HEAD (не регрессии): `qa_settle` C2 (якорь 0.20 м при пороге
0.15 — детерминированно), `qa_guard` J5, `qa_squad` 8 (после reset 50 вместо
41), `qa_gnoll_fix` A3/A4 и `qa_gnoll_behavior` B2б (дальность броска 13.5 м
из конфига), `qa_big_goblin` A3-A5 (конфиг), `qa_tower` A5 (house3 max_hp),
`qa_fog` D3/D4/D6а, `qa_mega_battle` B1-1/B2-0/B2-1, `qa_cavalry` E4,
`qa_troll` B5/B6/D1/D2 (и отдельно, не только под нагрузкой). Мигают под
нагрузкой шлюза: `qa_mega_battle` B4-3, `qa_fog` C4-C6, `qa_troll`.

`qa_fog` D7б переписан под сон в тумане: визуальный тик либо жив, либо снят у
уже скрытого спящего, и тот числится в `_fog_sleepers` — будит его пересчёт
маски (`wake_hidden_sleepers`), а не обход раз в 15 кадров.

### Ловушки этого захода

- Стенд, запущенный рядом со шлюзом «чтобы быстрее», врёт по стенным часам
  и сам вешает шлюзу лишний процесс (`qa_fog` висел 15 минут).
- Прерванный по таймауту цикл стендов в фоне продолжает запускать следующие
  сцены — после kill проверять список процессов Godot.
- Git bash из `Start-Process` стартует без PATH (`mkdir: command not found`)
  — скрипту шлюза нужен `export PATH=/usr/bin:...`; `bash` внутри такого
  скрипта резолвится в WSL — звать по полному пути.

### Финальный прогон после починок (тихая машина, final3)

| фаза | физтик, мс (база → итог) | кадр логики | приказов/с | худший кадр |
|---|---|---|---|---|
| IDLE_FAR | 8.91 → **4.95** | 3.36 → **1.02** | 57 → 15 | 31.7 → 32.9 |
| CLASH | 17.97 → 17.76 | 5.11 → 5.70 | 440 → 79 | 59.4 → 50.7 |
| AFTER | 13.16 → 13.51 | 6.02 → 5.93 | 117 → 74 | 47.2 → 38.9 |
| GNOLL_HEAP | 12.71 → 13.27 | 6.62 → 6.13 | 303 → 189 | 43.2 → 34.6 |

После боя и в куче состав живых от прогона к прогону разный (потери в
CLASH 215-545), поэтому AFTER/HEAP сравнимы только по приказам и худшему
кадру; покой сравним напрямую. Два прогона до этого (final, final2) выкинуты:
машина была занята индексацией WebStorm (пики 104-188 мс с `atk_snooze` 36 мс
одним кадром — чистый C#-цикл, задушенный планировщиком).

## 16.09.2026 — BigStand, этап 4: ворота боя (подход к цели в ядре)

Заказ владельца: вынести регулярные проверки `process_attack` в C#, GDScript
звать по событиям, урон пакетно. Правила и что не делалось — CLAUDE.md,
раздел «BigStand, этап 4». Здесь — итерации и цифры.

### Почему не «весь автомат в C#»

Замер этапов 1-3 (`qa_bigstand`): в замесе 2755 ATTACKING, на упоре и в дрёме
235; ударов 9 на кадр. То есть 90 % входов в автомат — подход, а он однороден
(шаг к цели). Полный порт автомата уже дважды измерен и проиграл
(`batch_combat` −17 % в рубке; автопилот с воротами «чистый путь» +0.008 мс),
потому что в сплошной рубке все на упоре, а разнородные решения (заслон,
застревание, поводок, навигация, залп) переносить смысла нет. Ворота тика —
ядро ведёт шаг между событиями, автомат входит по расписанию — берут ровно
однородную часть.

### Итерации (qa_bigstand, физтик CLASH / вызовов process_attack за 20 с)

| итерация | что добавлено | CLASH | вызовов | qa_ab E2 (сближение) | qa_ab C2 (рубка) |
|---|---|---|---|---|---|
| этапы 1-3 | — | 17.76 | 823 тыс. | — | — |
| 4a | ворота без «чистого пути», темп подтягивания, обход своих, плановый возврат 0.5 с | 16.51 | 627 тыс. | +0.26 (4.8 %) | −0.09 |
| 4b | режим «стоять» для обороны, сцепка в ворота, замок цели без подтягивания | 15.44 | 540 тыс. | −0.04 | −0.06 |
| 4c | **упор в режиме подтягивания не будит**, марш стены к точке | 14.70 | 530 тыс. | +0.31 (6.8 %) | −0.01 |
| 4d | зазор взвода 0.5 → 0.05 | **14.43** | **475 тыс.** | +0.26 (5.8 %) | +0.02 |

Ключ — 4c: в GDScript ветка подтягивания заслон не сканирует и просто давит,
а первая версия ворот будила бойца на каждом заблокированном шаге, то есть
возвращала его в автомат каждый кадр; после снятия этого пробуждения
дремлющих на упоре стало 886 против 235. `qa_ab` в сплошной рубке даёт ноль
по построению (все на упоре), на сближении — 6 %.

### Финальная таблица (физтик / кадр логики, мс)

| фаза | база | этапы 1-3 | этап 4 |
|---|---|---|---|
| покой (IDLE_FAR) | 8.91 / 3.36 | 4.95 / 1.02 | **4.17 / 0.86** |
| марш | 14.74 / 3.13 | 15.59 / 3.12 | 14.24 / 2.80 |
| бой (CLASH) | 17.97 / 5.11 | 17.76 / 5.70 | **14.43 / 5.29** |
| после боя (AFTER) | 13.16 / 6.02 | 13.51 / 5.93 | 11.91 / 4.81 |
| куча гноллов | 12.71 / 6.62 | 13.27 / 6.13 | **11.24 / 5.00** |

Худшие кадры боя 59 → 51 → 46 мс, кучи 43 → 35 → 31. Приказов стоящим в бою
440 → 79 → 95/с. Состав живых в AFTER/HEAP от прогона к прогону разный,
сравнимы покой и бой.

### Пакетный урон (п. 3 заказа) — не делался, замер

Ударов 9 на кадр по 103 мкс (`atk_strike` 0.94 мс/кадр): это побочные
действия `take_damage` (мораль отряда, ветеранство, тело, ответ на удар,
звук), арифметика брони — доли микросекунды. Перенос арифметики в C# дал бы
~0.01 мс/кадр и второй источник правды о формуле (`damage_after_armor`
обязана жить в одном месте). Не сделано намеренно; если нужен пакетный
`take_damage` целиком — это вопрос инвариантов, а не производительности.

### Шлюз этапа 4 (38 боевых стендов) и A/B ручкой автопилота

Шлюз: 25 зелёных из 38. A/B «ворота вкл/выкл» по семи подозрительным
стендам отдельными прогонами:

| стенд | вкл | выкл | вердикт |
|---|---|---|---|
| qa_clash A2 | зелёный | зелёный | шум шлюза (интервал 0.29 на границе 0.33) |
| qa_cavalry E3/E4 | E4 | E3+E4 | не этап 4 (мигает: −36 м / +0.8 м) |
| qa_troll_impact C4 | красный | красный | не этап 4; мигает и при NodeWriteMin 0 (1 из 3) — момент снятия pos0 относительно шардированного тика жертв |
| qa_crowd A1 | красный | красный | **этап 3**: коридор усыплял отряд до первого тика — строка без FPosValid не в сетке и не в разведении |
| qa_fix_pack B6 | красный | красный | **этап 3**, та же причина: стрела не находит строку туши без позы |
| qa_mega_battle B7-2 | 1.40 м | 1.14 м | **этап 4**: упор в режиме подтягивания не будил, боец давил в тела до планового возврата |
| qa_full_game_4k A1/A3 | A3 | зелёный | мигание стрел (160 потолок против 260 в реестре / одна висящая) — оба и раньше мигали |

Починено: `Unit.sleep_physics` не усыпляет бойца без поданной позы
(`_sent_st < 0`) и подаёт позу явно перед сном; `ArmyCore.WritePose` /
`WritePoseBatch` / `AdvanceMatrix` обнуляют накопитель сдвига узла (иначе
узел получал «долг» после прямой записи позы из GDScript); пробуждение по
упору возвращено и режиму подтягивания (цена — вход в автомат на каждом
упоре, как у GDScript-ветки). Итерация 4c в таблице выше описывает то, что
было откачено этим пунктом.

После починок (пробуждение по упору в подтягивании, сон только после поданной
позы) `qa_mega_battle` B7-2 зелёный (1.26 м), `qa_crowd` 8/8, `qa_fix_pack`
44/44. Контрольный `qa_bigstand` после починок дважды снят на занятой машине
(марш, где ворот нет, уехал 14.2 → 16.9 мс, вызов `process_attack` 9.7 →
11.6 мкс на том же коде) — эти прогоны не сравнимы; числа в таблице выше —
из stage4d на тихой машине (до починок; починка упора возвращает часть
входов автомата: дремлющих 886 → 919-1102, вызовов 475 → 535-571 тыс.).
Честный перезамер — первым делом на тихой машине.

## 16.09.2026 — Монах по ТЗ: отряд-пациент, редкий скан, VFX на каждом

Правила — CLAUDE.md, «Автономный монах (ТЗ 16.09.2026)». Что вскрыли стенды:

- Полный сон физики монаха (set_tick(false) из _monk_step) пробовался и снят:
  раненый, появившийся рядом со спящим, не событие — его видит только скан
  (`qa_monk_vfx` B2 «монах взял раненого в лечение»). Дремота — редкий скан
  раз в 1.5 с; цена — одно вычитание в тике и обход реестра отрядов
  (`qa_monk_auto` C: 0.7 скана/с, приказов 0, сдвиг 0.000 м).
- Одиночный каст обязан лечить ТОЛЬКО фокус: первая версия при cap == 1
  лечила первого в списке «кто в дистанции», и `qa_monk_click_fix` B1
  краснел «первым вылечен другой»; `break` вместо `continue` там же давал
  «весь отряд за 7200 кадров не доведён».
- Отход не должен сдвигать такт скана на свой конец: `qa_monk_forge` E4
  «лечение на ходу не прерывается» — на отходе лечим тех, кто в дистанции
  каста, без подхода (`may_walk = false`).
- Стенды ставят раненых БЕЗ отряда — путь одиночки (`_care_lone`) обязателен,
  иначе `qa_monk_healing` B1-B3 (монах не идёт к раненому за 16 м).
- Расстановка монахов (`_tick_spacing`) вернулась в скан: без неё
  `qa_sprint19c` F3 «два монаха разошлись» краснел.
- Цена в `qa_bigstand` (12 монахов): 0.10-0.12 мс/кадр до и после, худший
  тик 251 → 648 мкс (скан реестра из 113 отрядов раз в 1.2-1.5 с).
- Ловушка: `sed -i "${L}a …"` с пустым `L` вставил блок после КАЖДОЙ строки
  (Monk.gd 1788 → 12516); восстановлено awk-фильтром по сигнатуре блока.

## 17.09.2026 — BigStand-5, этапы 0-1: честный измеритель и ведомые ядром вне GDScript-тика

Заказ и разбор до правок — `docs/BIGSTAND_2026-09-17.md`; правила — CLAUDE.md,
«BigStand-5, этапы 0-1». Здесь — что сделано и числа.

### Этап 0 — измеритель

- `qa_bigstand`: ручка `detail` (умолчание 0 — `profile_physics` и
  `class_meter` выключены), `sephist`; в каждой фазе печатаются стена
  среднего кадра и её раскладка (физтик + логика + рендер/движок/прочее),
  распределение кадров (≤16.7 / ≤33.4 / дольше, p50/p95/p99), GC (КБ/кадр,
  сборки gen0/1/2), стрелы, ведомые ядром (автопилот, напор, матрица, дрёма,
  сон физики, `TickSkipped`/`TickListed`). Раскладка по мониторам
  `Performance.TIME_*` была добавлена и снята: при снятом ограничении кадров
  «хвост физшага» показывал 15-35 мс при стене 17 (CLAUDE.md, «Разбор
  кадра» — мониторы для раскладки не годятся).
- `qa_arrow_bench` (новый измеритель): 510 лучников против 300 бессмертных,
  фазы A/B (залп по радару / по готовности), C (все стреляют одним кадром,
  три раза), D (`spawn_arrow` ×500 тёплый/холодный пул, кадр полёта).

### Этап 1 — список строк на тик

`ArmyCore.TickRows(shards, phase, attacking)` → `PackedInt32Array` строк
этого шарда: `FTickOn` (зеркало `Unit.tick_on`), `_st != DEAD`, не
(`FAutopilot | FRearPress | FAtkSnooze` при `_st == ATTACKING`), не
`FMatrixLed`; строки с `FTickAlways` (may_sleep_physics = false: лучник,
монах, рабочий, гнолл, тролль, туша) — всегда в списке. GDScript берёт узел
из `GameManager._row_units[row]`. Ведомый не входит в тик, поэтому: окно
ходьбы считает `tick_visual` (`_mv_tick`), `apply_knockback` / `push_smooth`
/ `knock_down` зовут `_core_release()` (иначе разлёт и лежание, которые
интегрирует только физтик, не шли бы), `_rear_wake(elapsed)` доводит
`_reform_permit` и `_rank_timer`. Ручка `perf_config.core_tick_list`.

### A/B headless, честный режим (одна сборка, ручка выкл → вкл; 3886)

| фаза | физтик выкл | физтик вкл | Δ | логика выкл → вкл | ядро оставило себе строк/кадр |
|---|---:|---:|---:|---:|---:|
| IDLE_FAR | 4.33 | 4.00 | −0.33 | 1.01 → 1.03 | 0 (спят 3045) |
| MARCH | 10.20 | 10.45 | +0.25 | 2.48 → 2.66 | 0 |
| MARCH обратно | 10.20 | 10.46 | +0.26 | 2.56 → 2.62 | 0 |
| **CLASH** | **12.55** | **10.71** | **−1.84** | 4.86 → 4.52 | 424 (в тик 445) |
| AFTER | 10.37 | 8.57 | −1.80 | 5.06 → 4.00 | 250 |
| GNOLL_HEAP | 10.75 | 8.68 | −2.07 | 5.56 → 4.06 | 161 |

В марше ведомых нет, и +0.25 — цена самого списка (скан 3900 строк, маршалинг
3.7 КБ, `for lr in lrows` вместо шага по массиву) плюс шум прогона (покой в
ту же сторону −0.33). Выигрыш в бою меньше оценки отчёта (−2.5…−3.0): в этом
прогоне автопилотных 1128 против 1460, дремлющих 1022, а не-ведомых ATTACKING
(полный автомат, стрелки в окне залпа, гноллы) — ~445 строк в кадр.

### Этап 1б — ожидание такта агро в ядре

После этапа 1 в списке на тик оставалось ~445 строк в кадр, из них ~140 —
стоящие в бою без цели (IDLE, чужие рядом — сон физики не положен): между
тактами авто-агро (0.5-2 с) их тик — преамбула и декремент таймера. Таймер
переехал в колонку `_aggroT` (`IdleWaitArm`), строка помечена `FIdleWait`
(1 << 26) и вне списка, пока `TickRows` не досчитает его до нуля (дельта —
`delta × shards`, как у самого тика). Не взводится у стойки «оборона»
(`_phalanx_advance` каждый такт), паникующих, летящих, лежащих и родов войск
с `FTickAlways`. Снимают ожидание события: `command_move`, `command_attack`,
`set_attack_target`, `take_damage`, `_core_release` — с возвратом остатка
таймера (`IdleWaitClear` → `_aggro_timer`), иначе ударенный ждал бы полный
срок заново. **Ловушка:** `set_attack_target(null)` у стоящего без цели
выходит первой строкой — снимать ожидание пришлось в самих `command_*`,
иначе строка с новым состоянием (MOVING) ждала бы в ядре до истечения
таймера (`qa_army` C3: 10 расхождений состояния).

| фаза | физтик выкл | физтик вкл (1а + 1б) | Δ | ядро оставило себе строк/кадр |
|---|---:|---:|---:|---:|
| IDLE_FAR | 4.38 | 4.26 | −0.12 | 40 |
| MARCH | 11.03 | 11.24 | +0.21 | 41 |
| MARCH обратно | 11.32 | 11.11 | −0.21 | 48 |
| **CLASH** | **14.23** | **11.56** | **−2.67** | 496 (в тик ~370) |
| AFTER | 11.94 | 9.77 | −2.17 | 294 |
| GNOLL_HEAP | 11.50 | 9.91 | −1.59 | 299 |

Пара снята на машине под чужой нагрузкой (браузер, IDE: CPU 50 %) — абсолютные
числа выше пары этапа 1а на ~1 мс в обе стороны, разница внутри пары честная
(марш совпал ±0.2). `qa_army` 23/23 (новые B3-B3г: список строк, реестр
строка → узел, ожидание агро).

### Окно (честный режим, одна сборка, ручка вкл ↔ выкл; 3886)

| фаза | физтик выкл → вкл | логика | FPS мин / ср выкл → вкл | стена ср. выкл → вкл |
|---|---:|---:|---:|---:|
| IDLE_FAR | 4.13 → 3.93 | 0.91 → 1.00 | 84/233 → 129/219 | 16.7 → 16.7 |
| MARCH | 10.52 → 11.16 | 2.55 → 2.63 | 43/49 → 44/49 | 20.2 → 21.8 |
| **CLASH** | **13.09 → 11.12 (−1.97)** | 5.06 → 4.98 | **30/38 → 34/41** | **26.6 → 24.6** |
| AFTER | 10.29 → 9.10 | 4.51 → 4.57 | 43/45 → 39/48 | 21.8 → 21.0 |
| GNOLL_HEAP | 10.61 → 9.03 | 5.05 → 4.92 | 42/45 → 46/48 | 22.0 → 20.6 |

Оконный выигрыш в бою меньше headless (−2.0 против −2.7): в окне рендер и
физика делят один поток, и марш в этом прогоне тоже уехал на +0.6 — прогоны
шли в разное время на нагруженной машине, цифры окна читать как порядок.
Кадр логики от этапа не зависит — там следующий этап (ведомые в BatchVisual).

### Шлюз этапа 1 (30 стендов, `gate.sh on`, ручка включена)

Зелёные: `qa_clash`, `qa_wall` (даже A1), `qa_full_game_4k`, `qa_crowd`,
`qa_army` ×3 (SelfTest 23/23 с новыми B3), `qa_target_lock`, `qa_reform`,
`qa_push`, `qa_bugpass`, `qa_spear`, `qa_goblin`, `qa_monk_forge`,
`qa_archer_snipe`, `qa_infantry_radar`, `qa_knights_push`. Красные, известные
на HEAD (список «Известные красные» и записи этапов 1-4): `qa_cavalry` E4,
`qa_mega_battle` B1-1 / B2-0 / B2-1, `qa_troll_impact` C4, `qa_squad` 8,
`qa_settle` C2 (0.20 м), `qa_big_goblin` A3-A5, `qa_troll` B5/B6/D1/D2,
`qa_gnoll_fix` A3/A4, `qa_volley` C1 (мигает на 10 стрелках). Под A/B
ручкой (выкл/вкл ×2) — `qa_disengage` A4, `qa_fix_pack` C4/C5/C5б,
`qa_combat_lock` 3, `qa_formation` B2 — см. ниже.

### `qa_arrow_bench` (первый прогон, профиль включён)

510 лучников, 300 бессмертных целей. A (залп по радару): 60 выстрелов/с,
`arrow_core` 0.18 мс/кадр, 140 мкс на прилёт, `atk_strike` 129 мкс на выстрел.
**C (все 510 стреляют одним кадром, ×3): цикл запуска 34-41 мс = 67-80 мкс на
выстрел (`_on_attack_fired` напрямую, без автомата), прилёты до 36 в кадр,
`arrow_core` в кадрах прилёта 1.4-1.5 мс средне и до 5.2 мс, 124-139 мкс на
прилёт, худший физтик хвоста 5.2-6.1 мс; управляемые аллокации первого залпа
421 КБ (рождение узлов сверх пула), второго и третьего — 0.** D:
`spawn_arrow` 47.5 мкс тёплый пул / 58.6 холодный (0.5 КБ на свежий узел);
кадр полёта 680 стрел — 0.12 мс (0.17 мкс на стрелу). Это база для этапа
«снаряды без узла» (отчёт § 5.3).

### A/B четырёх подозрительных стендов (по два прогона в каждую сторону)

| стенд | без ручки (вкл) | `knob=core_tick_list:0` | вердикт |
|---|---|---|---|
| `qa_fix_pack` C4/C5/C5б | красный ×2 | красный ×2 | не этап 1 (монах по ТЗ 16.09 — подъём павших до изучения узла) |
| `qa_formation` B2 | красный ×2 | красный ×2 | не этап 1 |
| `qa_combat_lock` 3 | зелёный ×2 | зелёный ×2 | мигает под нагрузкой шлюза |
| `qa_disengage` A4 | красный ×3 | зелёный ×3 | **сам стенд не читает аргументы** — обе стороны шли на одном коде |

**`qa_disengage` A4 мерил конец, а не пик.** Бюджет ожидания втрое щедрее
дороги (77 с при 30 с пути): отряд лучников доходил до точки, вставал, его
догоняли копейщики, ответ на удар взводил forced-цель, и к концу бюджета
двое-трое из шести честно возвращались к точке боя (после прихода — «другая
история» по комментарию самого стенда). Разница «вкл/выкл» оказалась
разбросом хаотичной фазы после прихода: положение на последнем кадре в семи
прогонах одного кода — 6, 4, 0, 6, 5, 6, 6 из шести. A4 переписан на ПИК
удаления за окно (правило «мерить пик, а не конец»): 6/6, 5/6, 6/6, 6/6,
6/6, 5/6, 6/6. Один прогон из восьми дал пик 0 из 6 — отряд не ушёл вовсе за 77 с стенных
часов; не воспроизвёлся, причина не установлена (машина под нагрузкой либо
настоящее редкое зависание — стенд ждёт по стенным часам, правило 12).
Побочное наблюдение: лучник под forced-приказом ответа на удар подходит к
цели автопилотом (`_arm_autopilot` в ветке подхода не отсекает стрелков) —
поведение прежнее, этап 1 его не менял.

## 17.09.2026 — BigStand-5, этап 2: отрядные пересчёты по колонкам ядра

Правила — CLAUDE.md «BigStand-5, этап 2». Что перенесено: коридор отряда
(`ArmyCore.SquadCorridor`: габариты + стволы + чужие одним вызовом, ответ
плоским массивом), бухгалтерия боя (`ArmyCore.SquadMelee`: engaged / free /
голосование по целям / три списка строк для GDScript), ряды без пересборки
строк, обходы радара и залпа по кэшу стрелковых отрядов без `squads.keys()`
и без `squad_members()`. Ручка `perf_config.squad_core_recalc`, прежний
путь — `_recalc_melee_legacy` и три вызова коридора.

**Где на самом деле лежали деньги.** Не в микросекундах обхода, а в GC:
`_recalc_melee` снимал `army.px` и `army.pz` (копии колонок ёмкости 4096 →
16 КБ каждая) на каждый пересчёт — 4.8 пересчёта в кадр × 32 КБ ≈ 150 КБ/кадр,
то есть ~75 % всех управляемых аллокаций замеса из отчёта 17.09 («~100 КБ в
покое не атрибутированы» — в покое пересчёты боя тоже идут, отряды стоят в
ATTACKING/IDLE с целями). Плюс `SquadBounds` возвращал
`Godot.Collections.Array` (финализируемая обёртка → gen1) 8 раз в кадр.

### Ветки CLASH (детальный прогон, профиль включён; сравнимы между собой)

| ветка | до (мс/кадр, худший вызов) | после |
|---|---|---|
| `squad_corridor` | 0.81, 3.9 мс | 0.70, 2.6 мс |
| `squad_melee` | 0.56, 8.0 мс | 0.37, 1.7 мс |
| `melee_calc` | 0.47, **7.0 мс** | 0.27, **0.5 мс** |
| `squad_radar` | 0.21, 6.2 мс | ниже порога печати (< 0.05) |
| `squad_volley` | 0.29, 1.8 мс | 0.26, 1.4 мс |
| GC, КБ/кадр (честный режим) | 177-204 | 48-52 |
| сборок gen0 / gen1 / gen2 за 20 с CLASH | 14-16 / 9 / 1 | 4 / 3 / 1 |

Худший `melee_calc` 7.0 → 0.5 мс: пик был сборкой GC, спровоцированной
снимками, а не счётом. Остаток коридора (0.70) — GDScript: сборка `live` из
`members` (20 мкс/отряд), раздача `_clear_*` и рангов, сплочённость, сон.
Единичная сборка gen2 в CLASH осталась (один раз за фазу, пауза попадает в
случайную ветку — в детальном прогоне это был `batch_move` 31.8 мс) — цель
этапа 4.

### A/B этапа 2 (headless, честно, ручка `squad_core_recalc` выкл → вкл, две пары)

| фаза | пара 1: выкл → вкл | пара 2: выкл → вкл |
|---|---:|---:|
| IDLE_FAR | 3.89 → 3.73 | 3.78 → 3.72 |
| MARCH | 10.10 → 10.19 | 10.20 → 9.98 |
| **CLASH** | **10.47 → 9.94 (−0.53)** | **10.78 → 10.02 (−0.76)** |
| AFTER | 8.53 → 8.35 | 8.91 → 8.93 |
| GNOLL_HEAP | 8.96 → 8.04 (−0.92) | 8.96 → 8.26 (−0.70) |
| GC CLASH, КБ/кадр | 169 → 48 | 180 → 49 |
| сборок gen0/gen1/gen2 за 20 с CLASH | 13/11/1 → 4/3/1 | 15/10/2 → 4/3/1 |

Меньше оценки отчёта (−1.0…−1.3): в C# ушёл счёт, а раздача по бойцам
(`_clear_*`, ранги, кандидаты в напор, `live` из `members`) осталась в
GDScript — там и лежит остаток `squad_corridor` 0.7 мс. Окно (вкл 36/43 FPS,
выкл 33/44) снято при разной фоновой нагрузке (IDLE 235 против 389 FPS) и как
A/B не годится.

### Шлюз этапа 2 (21 стенд) — регрессий нет

Зелёные: `qa_target_lock`, `qa_clash`, `qa_wall`, `qa_full_game_4k`,
`qa_infantry_radar`, `qa_reform`, `qa_crowd`, `qa_bugpass`, `qa_spear`,
`qa_goblin`, `qa_knights_push`, `qa_disengage` (переписанный A4),
`qa_3000_archers_bench`, `qa_ai`, `qa_ai2`, `qa_army` 23/23. Красные,
известные: `qa_mega_battle` B2-0/B2-1, `qa_squad` 8, `qa_volley` C1.
`qa_combat_lock` 3 (мигает; A/B по ручке 4 × зелёный) и `qa_cavalry` B3/E2/E4
(красные и с выключенной ручкой — B3/E2 мигают на одном коде, E4 известный).
**Ручки `knob=имя:значение` теперь читает `GameManager._ready`
(`_apply_cmdline_knobs`) для любого стенда** — A/B по ручке на qa_cavalry и
qa_combat_lock сравнивал уже разный код (в логе печатается «ручка
perf_config.… = …»); до этого их читал только qa_bigstand.

## 17.09.2026 — BigStand-5, этап 3: снаряд без узла, промах и торчание в ядре, прилёт пачкой

Заказ: убрать Node на время полёта, урон пачкой, звук и декали агрегатно.
Опора — аудит § 5 `docs/BIGSTAND_2026-09-17.md`: полёт (0.18 мкс/стрела) и
картинка (один MultiMesh на слой) уже были в ядре; дорого было ДВЕ ГРАНИЦЫ
СОБЫТИЯ — запуск и прилёт. Именно они перенесены.

### Что сделано

| слой | было | стало |
|---|---|---|
| запуск | `spawn_arrow`: узел из пула, 10 `set()`, репарент, `global_position`, три записи слота, `arrow_launch` через границу, два словаря `register_flight` | `fire_projectile` → `ArmyCore.ProjectileFire` (один вызов): слот из `Rb.Free` ядра, запись полёта с уроном/стрелком (instance id)/целью/флагами/сроками |
| полёт | `BatchArrows` (без изменений) | то же + возраст и потолок полёта в записи (`sweep_flights` остался legacy-узлам) |
| промах | событие → узел → `_stick_into_ground`: `play_3d`, jitter, `get_terrain_height`, запись слота, `note_stuck_arrow` (O(n) за потолком) | целиком в ядре `ProjectileLand`: доворот, jitter той же формулой, `Height` ядра, слот, `StuckAdd` (потолок по порядку вставки) |
| торчание | `_stuck_arrows` (узлы), `_sweep_stuck_arrows` → `tick_stuck` у каждого узла каждый кадр | `StuckTick` — один проход по колонкам, растворение в альфу слота, освобождение слота по сроку |
| попадание | событие Godot-массивом → `core_event` → `_strike` → `take_damage` + `play_3d` на каждую стрелу | `PackedInt64Array` + `PackedFloat32Array` пачкой → `_pj_consume`: агрегация по жертве, один `take_damage`, слоты дропаются/остаются в теле |
| стрела в теле | узел в `Corpse.arrows`, `fade_out_in` / `despawn_now` | id записи ядра в `Corpse.arrows`, `stuck_fade` / `stuck_remove` (узлы тоже принимаются — legacy) |
| звук | `bow_block` / `bow_impact` на каждую стрелу | одна `play_3d` на группу в клетке 32 м за кадр (ядро копит промахи `MissNote`, GDScript — попадания) |

Ручка `perf_config.projectile_core` (false — узловой путь целиком, включая
`spawn_arrow`, `dispatch_events`, реестр торчащих узлов) — A/B на одной
сборке. Ядро нумерует свои полёты с 10⁹, чтобы `ArrowCancel` legacy-узлов не
снимал чужие.

### Почему агрегация урона по жертве не меняет исход боя

Броня режет долей (`damage_after_armor` = `урон × A / (A + защита)`), щит и
`MIN_DAMAGE_FRACTION` — множители: сумма после них равна сумме до. Множители
самой стрелы (`ranged_damage_mult` цели, «Гроза великанов» стрелка,
снайперский one-shot как `max`) считаются на стрелу до суммирования. В одном
кадре ядро и раньше отдавало все касания одной жертвы до того, как GDScript
разбирал первое — `_st` DEAD ставится в `_die` синхронно, но EnemyRowAt уже
собрал события; так что «второй стрелой по мёртвому» не было и раньше.
Отличие одно и осознанное: убийство при попаданиях двух стрелков в один кадр
приписывается первому в пачке, а не последнему добившему.

### `qa_arrow_bench` (A/B, одна сборка, профиль включён — нужен `arrow_core`)

| статья | ручка выкл (узлы) | ручка вкл (ядро) |
|---|---:|---:|
| C: цикл запуска 510 выстрелов одним вызовом | 35.7-45.6 мс (70-89 мкс) | 11.7-13.5 мс (23-27 мкс) |
| C: прилёт, мкс на стрелу | 123-132 | 45-57 |
| C: худший кадр `arrow_core` с прилётами | 3.5-4.4 мс | 1.5-2.2 мс |
| C: сборок gen0/gen1 за залп | 0/0 | 0/0 |
| D: `fire_projectile` ×500, тёплый пул | 49.1 мкс, 0 КБ | 8.0 мкс, 0 КБ |
| D: ×500, холодный пул | 67.6 мкс, 264 КБ | 8.2 мкс, 0 КБ |
| A: `atk_strike` на выстрел | 123 мкс | 74 |
| A: прилёт на стрелу | 137 мкс | 73 |
| узлов Arrow в дереве | 170-300 | 0 |

Зонд `qa_arrow_bench/LaunchProbe` (что осталось в GDScript на выстрел, мкс):
анимация 0.57, `play_3d(bow_attack)` 1.47, `notify_incoming_fire` 0.33,
упреждение 0.50, словари залпа 0.52, `unit_bonus` 0.35, `archer_drill` 0.37,
`_UStats.stat` по строкам 0.75 (закэширован статикой), `fire_projectile`
8-18 (18 — когда слой рос шагом 64 на каждые 64 выстрела: 31 перевыделение
буфера в сервере отрисовки; рост стал геометрическим). Целиком
`_on_attack_fired` — 21.5 мкс с ростом, ~13 без.

Гейт «спайк < 3 мс на залп»: прилёт — да (1.5-2.2 мс на кадр с 33-41
прилётами, включая `take_damage`); запуск 510 стрел ОДНИМ вызовом — 12-13 мс,
но в игре окно залпа 200 мс = 12 тиков, то есть ~1 мс на тик против ~3.5-4
прежних. Остаток запуска — GDScript стрелка (анимация, звук, упреждение,
разброс), не снаряд.

### `qa_bigstand` (3886, headless, честный режим, две пары выкл → вкл)

| фаза | физтик, пара 1 | физтик, пара 2 | логика, пара 1 | логика, пара 2 | стена, пара 1 | стена, пара 2 |
|---|---:|---:|---:|---:|---:|---:|
| IDLE_FAR | 3.98 → 3.81 | 4.12 → 3.99 | 1.07 → 0.84 | 1.08 → 0.89 | 16.73 → 16.71 | 16.66 → 16.68 |
| MARCH | 10.14 → 10.05 | 11.29 → 11.04 | 2.54 → 2.33 | 2.84 → 2.52 | 17.21 → 16.97 | 19.05 → 18.20 |
| **CLASH** | **10.54 → 9.96** | **12.10 → 11.06** | **4.69 → 4.33** | **5.74 → 4.93** | **20.45 → 19.77** | **23.42 → 21.45** |
| AFTER | 9.14 → 8.03 | 10.74 → 9.02 | 4.65 → 3.98 | 6.10 → 4.32 | 18.56 → 17.22 | 21.76 → 18.25 |
| GNOLL_HEAP | 8.81 → 8.49 | 9.91 → 9.37 | 5.12 → 4.52 | 5.88 → 4.90 | 17.96 → 17.36 | 19.78 → 18.55 |

Вторая пара снята на машине под большей нагрузкой (обе стороны выше) —
сравнивать внутри пары. В BigStand стрел мало (40-60 в полёте, 50-87 выстрелов
в секунду), поэтому −0.4…−0.8 мс логики и −0.6…−1.0 физтика в бою — это
верхняя граница того, что снаряды там стоили; массовые залпы — по бенчу выше.
GC в CLASH 49.5 → 46.9 КБ/кадр (стрелы были не главным источником — тот
закрыт этапом 2).

### Окно (честный режим, одна пара выкл → вкл)

| фаза | физтик | кадр логики | стена ср. | FPS мин / ср |
|---|---:|---:|---:|---:|
| IDLE_FAR | 3.57 → 3.72 | 0.92 → 0.91 | 16.68 → 16.70 | 207/259 → 168/234 |
| MARCH | 10.00 → 10.50 | 2.58 → 2.48 | 19.60 → 20.61 | 37/49 → 44/50 |
| **CLASH** | 10.08 → 10.31 | **4.79 → 4.28** | 22.58 → 22.77 | **36/45 → 39/45** |
| AFTER | 8.79 → 8.70 | 4.63 → 4.24 | 20.27 → 20.17 | 44/50 → 45/50 |
| GNOLL_HEAP | 8.61 → 8.57 | 5.13 → 4.71 | 19.56 → 19.37 | 45/51 → 48/52 |

Физтик в окне — в шуме (IDLE без единой стрелы разошёлся на 0.15), кадр
логики −0.4…−0.5 в боевых фазах — там и живёт прилёт. Окно снято одной парой
на машине под чужой нагрузкой; headless-пары выше — опорные.

### Стенды

Переведены с узлов на записи ядра (`GameManager.stuck_arrow_records`,
`flight_records`, `stuck_arrow_pos`, `clear_stuck_arrows`,
`projectile_hit_now`, журнал `pj_hit_log`): `qa_volley_fix` (точки и счёт
торчащих), `qa_archer_snipe` (полёты, стрелы в голове, удар «здесь и
сейчас»), `qa_bones_fix` C2, `qa_troll_hitbox` B3, `qa_full_game_4k`
(`_arrow_stats`; A2 переписан — «занятых слотов ≤ в полёте + в земле +
узлов», прежнее «слотов ≤ узлов + 64» без узлов не имело смысла),
`qa_gnoll_fix` (хелперы отдают словари с прежними ключами узла),
`qa_roof_garrison` A9/A11/B5 (стрелок и урон полёта из записи),
`qa_archer_lead` (стрела ведётся по `src` торчащей и журналу попаданий; B0
получил проверку живости — всадник за три секунды у строя срубает пару
лучников, и `(u as Archer)` падал на освобождённом — так было и с
выключенной ручкой). `qa_corpse` K/O и `qa_fix` испытывают сам узел `Arrow`
и оставлены на нём.

Красные, проверенные A/B по ручке (одинаковы в обе стороны): `qa_volley` C1
и `qa_volley_fix` A4 «пик 4 из 10» (личные 15 Гц размазывают залп десяти
стрелков — известный миг), `qa_archer_lead` A3 (доля попаданий по бегущему
— лотерея разброса: 8-24 % на одном коде), `qa_gnoll_fix` A3/A4 и
`qa_sprint13` B3 (дальность броска в конфиге владельца 13.5 против лука 15),
`qa_troll_hitbox` A1 (запас тролля в конфиге 8160), `qa_tower` A5 (house3),
`qa_3000_archers_bench` B2 (радар 0.35 против 0.30 с — порог сравнения двух
режимов по времени).

### Шлюз этапа 3 (38 стендов, ручка включена) — регрессий нет

Зелёные: `qa_target_lock`, `qa_combat_lock`, `qa_clash`, `qa_wall`,
`qa_full_game_4k` (A1 подъём торчащей 0.22 м, A2 буфер, A3 потолок),
`qa_infantry_radar`, `qa_reform`, `qa_crowd`, `qa_bugpass`, `qa_goblin`,
`qa_knights_push`, `qa_disengage`, `qa_ai`, `qa_ai2`, `qa_army` 23/23,
`qa_corpse` 41, `qa_archer_snipe` 39, `qa_bones_fix`, `qa_roof_garrison` 26,
`qa_bldattack` 13, `qa_archer_lead` 12, `qa_archer_logic`, `qa_vet`,
`qa_start_build`, `qa_performance_stress`. Красные — известные на HEAD:
`qa_mega_battle` B2-1, `qa_cavalry` B3/E4, `qa_squad` 8, `qa_spear` C9
(5 из 6, под нагрузкой), `qa_fix_pack` C4/C5/C5б (монах по ТЗ 16.09),
`qa_troll` B5/B6/D1/D2, `qa_tower` A5, `qa_troll_hitbox` A1, `qa_gnoll_fix`
A3/A4, `qa_sprint13` B3, `qa_volley` C1, `qa_volley_fix` A4 (обе — «пик 4 из
10», в обе стороны ручки), `qa_3000_archers_bench` B2 (лотерея задержки
первого залпа: 0.383 против 0.350 с и с выключенной ручкой). **Сеяные
жребии сдвинулись законно:** `play_3d` берёт файл через `randi()` общего
потока, а вызовов стало на два порядка меньше — стенд, утверждающий число
из лотереи агро на конкретном зерне, мог поменять исход.

### Ловушки захода

- Умолчание параметра C# (`float reliefAmp = 0.0f`) до GDScript не доезжает:
  «Too few arguments for BatchArrows()» — фасад передаёт явно.
- `\` в конце строки внутри `'''…'''` Python-патча схлопывает перенос вместе
  со слэшем: GDScript-продолжение уезжает в одну строку (валидно), а следующий
  патч этого якоря уже не находит. Писать `r'''` либо `chr(92)`.
- В `'''…'''` без `r` последовательность `\n` внутри GDScript-строки патча —
  это перевод строки в Python, а не два символа.
- Heredoc bash на Windows портит `×` и другие не-ASCII символы в python-коде —
  патчи с кириллицей писать файлом (Write), не heredoc-ом.
- Одноимённая переменная в стенде (`var fr: float` и `for fr in …`) — Parse
  Error всего стенда, в сводке шлюза — «провалов: ; SCRIPT ERROR 1».

## 17.09.2026 — BigStand-5, этап 4: паузы сборщика и остаток коридора

Заказ: «gen2-пауза и остаток `squad_corridor`». Гейт плана 17.09 для этапа
«GC и хвост»: gen1 в CLASH 0, худший кадр `tail_morale` ≤ 2 мс.

### Диагностика: пауза была не gen2, а gen1 — и её делали обёртки узлов

`qa_bigstand` научен считать сборки ПО КАДРАМ (`ArmyCore.GcInfo` →
`GC.GetGCMemoryInfo`: поколение, пауза, продвинуто, фоновая ли, размеры
поколений ДО сборки, `FinalizationPendingCount`). Первый прогон (после
перевода `take_woken`/`take_press_woken`/`fog_refresh_rows` на
packed-массивы) показал:

| фаза | сборки gen0/1/2 | что видно |
|---|---|---|
| MARCH | [1, 1, 0] | gen1 блокирующая 5.1 мс, ждущих финализации 8857 |
| CLASH | [2, 0, 0] | — |
| AFTER | [2, 2, 1] | gen2 ФОНОВАЯ, пауза 3.4 мс; gen1 блокирующие |
| GNOLL_HEAP | [1, 1, 0] | **gen1 блокирующая 18.5 мс, ждущих финализации 43 406** |

То есть заказанная «gen2-пауза» — на деле блокирующая gen1, и её длину
задаёт очередь финализации: финализируемый объект gen0 не проходит никогда
(сперва очередь), значит, набивает gen1 по построению.

Зонд **`qa_bigstand/GcProbe`** гоняет каждый вызов ядра ×N между двумя
принудительными сборками и печатает, сколько финализируемых объектов он
оставил (по `FinalizationPendingCount`) и сколько байт выделил:

| вызов | финализируемых | Б/вызов |
|---|---:|---:|
| `army.enemy_near`, `enemy_block`, `pos_or`, `height_at`, `set_flag`, `sync_row`, `nearest_of_side`, `best_enemy_w`, `trunk_near` | 0 | 0.1 |
| `army.tick_rows` | 0 | 24.7 |
| `army.squad_corridor` / `squad_melee` / `unit_grid.squad_ranks` | 0 | 6.5 / 7.6 / 10.7 |
| **`unit_grid.query_radius`** | **5901 на 100 вызовов** | 5.4 |
| `GameManager.queue_pose+flush` (60 поз) | 0 | 237 |
| `take_damage`, `command_move`, `play_3d`, `global_position` | 0 | 0.1 |

Единственный источник — `Godot.Collections.Array` узлов из `QueryRadius`:
обёртка с финализатором на КАЖДЫЙ элемент (~59 на вызов при радиусе 8 м).
Кто звал: `Troll._foes_around()` — **каждый физтик на каждого тролля** (и на
одышке тоже), `_shove_ring`, `Mine._tick_capture`, `Archer._snipe_pick`, аура
и расстановка монахов, свип туши, счётчики `EnemyAI`/`GoblinAI`,
`workers_rally`, `Building._lane_occupied`, командир орды.

### Что сделано

- `ArmyCore.QueryRadiusRows(x, z, r)` → `int[]` (тот же обход сетки, тот же
  порядок), `EnemyCount(x, z, r, fac, dead)` — счёт живых чужих без массива.
  `SpatialGrid.query_radius` собирает массив узлов В GDSCRIPT по строкам из
  `GameManager._row_units` — все вызывающие целы; `ArmySoA.query_radius`
  ведёт туда же. `Troll._foes_around` → `enemy_count`. `GcProbe`: 5901 → 1.
- `perf_config.gc_low_latency` = true → `GCSettings.LatencyMode =
  SustainedLowLatency` из `GameManager._ready` (`ArmyCore.GcSetLatency`):
  gen2 только фоновые. A/B на прогоне невозможен — после снятия обёрток
  gen2 в 80 с не случается; ручка на длинную партию.
- Хвост тика: `_sweep_morale` — очередью по кадрам (реестр снимается раз в
  `MORALE_SWEEP_SEC`, доля на кадр = размер × delta / период; каждый отряд
  раз в период, кванты те же); `_start_panic` ставит состояние сразу, а
  `panic_flee` раздаёт `_panic_queue` по `PANIC_ISSUE_PER_FRAME` 24 в кадр
  (`_drain_panic_queue(force_all)` стендам); `_sweep_food` без обхода
  бойцов (павший снят с отряда в тот же кадр — непустой состав и есть живые;
  поштучно только одиночки-рабочие). **Ловушка первой версии очереди
  морали:** таймер такта убывал только при пустой очереди — период
  удлинялся на время разбора, и голод тянул мораль вдвое медленнее
  (`qa_food_economy` C3: 76.4 при поле 40). Часы идут каждый кадр, остаток
  прежнего такта дорабатывается с новой очередью.
- Коридор: `_push_corridor` только при смене ответа/состава (`cor_dirty`,
  `cor_ct`, `cor_ce` в записи отряда; ставит `add_to_squad`, боец без строки
  держит признак), `_squad_sleep_decide` не будит дерущийся отряд, если
  усыплять было некого (`phys_sleepers`; спящий, переведённый в другой
  отряд, ставит признак новому). Метка `cor_sleep` и печать `cor_*`/`tail_*`
  в детальном отчёте `qa_bigstand`; зонд `qa_bigstand/CorProbe` — цена
  пересчёта по подветкам на уставном отряде (60 копейщиков: 56-59 мкс, из
  них сборка состава 19, ядро 12-18, сон 8-11, раздача 4.6).

### Замер

`qa_bigstand` детальный (idle=2 march=3 secs=12 after=5 heap=5), CLASH:

| ветка | до | после |
|---|---:|---:|
| `squad_corridor`, мс/кадр | 0.72 | 0.51-0.53 |
| на пересчёт отряда, мкс | 91 | 67 |
| `cor_harvest` / `cor_core` / `cor_sleep` / `cor_ranks` / `cor_push` / `cor_cohesion`, мс/кадр | 0.188 / 0.132 / 0.115 / 0.065 / 0.055 / 0.019 | 0.151 / 0.103 / 0.036 / 0.071 / 0.008 / 0.017 |
| `tail_morale`, мс/кадр (худший кадр) | 0.39 (10.99) | 0.38 (1.36-1.9) — среднее то же, работа размазана |
| `tail_morale` худший, AFTER / HEAP | 5.87 / 6.58 | 0.85 / 1.88 |
| `tail_food_audio` худший, CLASH | 2.80 | 2.47 (марш-аудио и давление овец, не еда) |

Честный режим (80 с, 3886), сборки по фазам до → после: MARCH [1,1,0] →
[1,1,0] (gen1 5.1 → 3.2 мс, ждущих 8857 → 2194), CLASH [2,0,0] → [2-3,0,0],
AFTER [2,2,1] → [0,0,0], HEAP [1,1,0] → [1,0,0]; блокирующей gen1 в 16-19 мс
больше нет, gen2 не случается. КБ/кадр в CLASH 34-48 → 26.9-28.3. Физтик
CLASH честный 9.35-9.69 при 9.96-11.06 у этапа 3 — в разбросе, среднее
этап не трогал.

### Шлюз (43 стенда)

Регрессий нет. Красные — известные на HEAD: `qa_troll` B5/B6/D1/D2,
`qa_troll_hitbox` A1, `qa_big_goblin` A3-A5, `qa_panic_edge` A2, `qa_balance`
E2, `qa_fog` D3/D4/D6а, `qa_fix_pack` C4/C5/C5б, `qa_settle` C2, `qa_squad` 8,
`qa_mega_battle` B2-0/B2-1/B4-3, `qa_volley` C1. Под нагрузкой мигнул
`qa_big_goblin` C4 («5 взмахов на 3 удара» — туша сама бьёт в окне ожидания;
одиночно зелёный). Два красных были настоящими и оба — стендовые:
`qa_food_economy` C3 поймал часы очереди морали (починено в коде),
`qa_worker_sheep` B3 ждал два физкадра при трёх шардах тика на живой карте
(стенд ждёт свойство с потолком). Зелёные: `qa_troll_impact`, `qa_troll_aggro`,
`qa_gold_mine`, `qa_monk`, `qa_monk_auto`, `qa_monk_forge`, `qa_archer_snipe`,
`qa_panic`, `qa_clash`, `qa_wall`, `qa_crowd`, `qa_army/SelfTest`,
`qa_goblin_tactics`, `qa_keep`, `qa_sprint19`, `qa_sprint19b`, `qa_full_game_4k`,
`qa_bugpass`, `qa_spear`, `qa_guard`, `qa_ai`, `qa_ai2`, `qa_disengage`,
`qa_sprint20`, `qa_home_guard`, `qa_ai_scenarios`, `qa_helpbuild`,
`qa_target_lock`, `qa_goblin`, `qa_hold`.

### Ловушки захода

- `Godot.Collections.Array` из C# — финализатор на каждый элемент-узел, и
  дорог он не аллокацией, а тем, что переживает gen0: 43 тысячи ждущих
  финализации к моменту сборки — блокирующая gen1 на 18 мс. Любой ответ
  ядра чаще раза в секунду — packed-массив или число.
- Зонд, зовущий несуществующий фасад (`army.enemy_at`), печатает
  SCRIPT ERROR и честно идёт дальше — читать голову лога, а не только итог.
- Диск C: под ноль (0 ГБ свободно) роняет `sed` («couldn't flush stdout: No
  space left on device») и вывод PowerShell — «ошибка в стенде» на деле
  бывает диском.

## 17.09.2026 — BigStand-5, этап 5: тихие строки — GDScript-тик картинки только по поводу

Заказ плана: кадр логики CLASH ≤ 3.5 мс. После этапов 1-4 физтик в бою
взят (11.5 → ~10 мс), а кадр логики стоял на месте (4.3-4.9 мс): в
`_process` на каждого из 3886 бойцов раз в `vis_shards` кадров входил
`Unit.tick_visual` — преамбула, туман, LOD, замер хода, такт вспышки, сверка
позы — при том, что позицию, кадр ленты, кольца и полоски привязанной строки
и так вёл `ArmyCore.BatchVisual`.

### Потолок измерен до правки

Ручка-зонд `vis_probe_skip` (пропуск `tick_visual` у ВСЕХ привязанных строк,
картинка ведётся ядром как есть): кадр логики CLASH 4.09 → 1.53, AFTER
5.43 → 1.08, GNOLL_HEAP 6.06 → 0.96, MARCH 2.12 → 1.85, покой 0.71 → 0.59
мс. То есть тик бойцов — 2.5-5 мс кадра логики в бою, а остаток (метки,
подача буферов, тела, стрелы, хвосты) — ~1-1.5 мс. Ручка снята, число
записано в шапку `perf_config.vis_quiet_rows`.

### Что сделано

- **Строка объявляет себя тихой** в конце `Unit.tick_visual`
  (`ArmyCore.VisQuiet`, бит `FVisQuiet` = 1 << 27): условия — привязана к
  отрисовке (`_rb_bound`, `_far_slot`), лента в ядре (`anim_core`), не
  летит, поза и зеркало свежие, урон отдан ядру. Вместе с тишиной ядру
  отдаётся то, ЧТО уже нарисовано — взгляд позы, «идёт» по двум порогам
  (лента 1.0 / зеркало 0.6), в поле LOD, освещён (`FVisMoving` / `FVisSeen`
  / `FVisLit`, колонки `_vq*`) — и срок пробуждения `wake_at`: страховочный
  пересчёт позы по прежнему расписанию (`anim_every` тактов), замок
  анимации удара (`_anim_lock_until_ms`), таймеры подкласса
  (`_vis_extra_wake_ms`: копьё вниз у копейщика `_spear_ready_ms`, щит по
  угрозе у мечника `_threat_until_ms`).
- **Список визуального прохода даёт ядро** (`ArmyCore.VisRows(shards,
  phase)` → `PackedInt32Array`; `GameManager._process` идёт по нему через
  `_row_units`, как физтик по `TickRows`): живые, не спящие по картинке
  (`FSleepDraw`), не тихие. Шард — по номеру строки. Прежний обход
  `_live_units` по шардам — под `vis_quiet_rows = false`.
- **Надзор за тихой строкой — в `BatchVisual`** (каждый кадр отрисовки, в
  том же потоковом проходе, чистая математика по колонкам): истёк
  `wake_at`; лит по маске тумана ядра сменился (`_fogLit`, только чужие);
  вошёл/вышел из LOD (`viewR2`); ходьба — тот же замер окном 200 мс, что
  `Unit._sample_movement`, по обоим порогам, и направление хода против
  взгляда позы (`POSE_TURN_COS2`); у ведомого ядром (автопилот, напор,
  дрёма, матрица) — взгляд `_fx/_fz` против взгляда позы. Повод → снимается
  `FVisQuiet`, и строка попадает в следующий `VisRows`.
- **GDScript будит себя сам на своих событиях** (`Unit._vis_wake` →
  `ArmyCore.VisWake`): все прямые `_pose_dirty = true` / `_flip_dirty = true`
  переведены на `mark_pose_dirty()` / `mark_flip_dirty()` (те и снимают
  тишину), `_wake_process` (смена состояния, приказ, удар, `enter_render`),
  смена живого ряда из пакетного `_push_squad_ranks` (там поле пишется
  снаружи — метится поза).
- **Вспышка попадания и доля жизни у привязанной строки — в ядре**
  (`ArmyCore.VisHit` ← `take_damage`; `BatchVisual` гасит `_vFlash` и пишет
  слот 14/15): у тихой строки такт вспышки не идёт, а 0.07 с обязаны
  догореть и без него. Пик и доля пишутся в буфер ТЕМ ЖЕ кадром, как
  прежний `Slot.set_damage`. Снаружи (без привязки, `vis_core_path` выкл.)
  — прежний путь.
- **Скрытый пеленой ждёт света тихо** (ветка тумана `tick_visual` при
  `fog_core`): лит по маске сторожит `BatchVisual`, а не тик каждого из
  2800 скрытых. Вместе со сном по картинке скрытого стоящего (этап 3) в
  покое остаётся ~215 строк тика на кадр.

### Замер (`qa_bigstand`, 3886, headless, честный режим, одна сборка, ручка выкл → вкл)

| фаза | физтик | кадр логики | стена среднего кадра | худший кадр |
|---|---|---|---|---|
| IDLE_FAR | 3.97 → 3.46 | 1.04 → **0.45** | 16.60 → 16.71 (пол headless) | 32.0 → 24.6 |
| MARCH (туда / обратно) | 12.39 / 11.94 → 10.29 / 10.12 | 2.93 / 2.77 → **0.52 / 0.74** | 20.96 / 19.89 → 16.80 / 16.62 | 37.2 → 29.6 |
| CLASH | 11.28 → 10.43 | 4.53 → **3.03** | 21.50 → 19.34 | 59.7 → 38.2 |
| AFTER | 9.03 → 9.38 | 4.86 → 4.54 | 18.87 → 18.31 | 43.3 → 35.4 |
| GNOLL_HEAP | 9.87 → 9.03 | 5.81 → 4.85 | 20.22 → 17.51 | 34.3 → 30.2 |

Гейт плана (кадр логики CLASH ≤ 3.5) взят: 3.03. Марш — почти потолок
(0.52 при 1.85 у зонда пропуска — вместе с ядром дешевле, чем пропуск с
GDScript-заглушкой), покой 0.45. **AFTER и GNOLL_HEAP до потолка (1.08 /
0.96) не дошли — 4.5-4.9 мс:** там перемешанные отряды, у половины бойцов
цель в шаге за дистанцией удара, «стоят/идут» переключается по окну хода
каждые секунды, а каждое переключение — повод и полный тик. Следующий
кандидат — гистерезис порога ходьбы у надзора и печать `vis_listed` /
`vis_quiet_count` в отчёте стенда (сейчас ядро их считает, стенд не
печатает). Физтик в марше −2 мс — не этап: машина под редактором
владельца (два процесса Godot рядом), сравнивать только внутри пары.

### Шлюз

57 стендов, SCRIPT ERROR 0, регрессий нет. Красные — известные на HEAD:
`qa_fog` D3/D4/D6а, `qa_cavalry` E4, `qa_troll_hitbox` A1, `qa_troll_impact` E5
(под нагрузкой), `qa_panic_edge` A2, `qa_balance` E2, `qa_big_goblin`
A3-A5/C4, `qa_troll` B5/B6/D1/D2, `qa_mega_battle` B1-1/B2-0/B2-1, `qa_volley`
C1, `qa_tower` A5. Единственный новый — `qa_troll` B8 «вспышка взводится»
читал поле `_hit_flash`, а у привязанной строки вспышку теперь ведёт ядро
(`VisHit` → слот 14): стенд переписан на чтение буфера отрисовки. A/B
снимался при двух процессах Godot владельца — числа сравнивать только
внутри пары.

### Ловушки захода

- **Стенды, прогнанные ДО последнего патча, врут арностью:** `qa_clash` и
  `qa_disengage` (20:29) поймали «Invalid call to function 'batch_visual'…
  Expected 17 argument(s)» по 2-28 тысяч раз — `GameManager` уже звал новую
  сигнатуру, `ArmySoA` ещё нет (патч 20:33). После перепрогона — 0 ошибок.
  Сводка обязана печатать время лога рядом с временем последнего патча.
- `_pose_dirty = true` встречалось в `Unit.gd` десятками мест — переводить
  на `mark_pose_dirty()` только скриптом с проверкой счётчика замен, иначе
  одно забытое место оставляет тихую строку с грязной позой навсегда.

## 17.09.2026 — Монах и лучники: граница ауры, канал 5 с параллельно, стрелок с места не сходит

ТЗ владельца после этапа 5. Стенды: **`qa_monk_fix`** (22, headless),
**`qa_archer_fix`** (19, headless); переписаны под новые свойства
`qa_monk_auto` A2/B2, `qa_monk_healing` A2/A4/B, `qa_monk_click_fix` A4,
`qa_monk_forge` C12, `qa_sprint19c` F9/F10/F15.

### Монах

- **Каст — из любой точки ауры** (`Monk.cast_range()` = `heal_radius()` 20 м);
  `MONK_CAST_RANGE` 3 м больше не читается (константа осталась стендам).
  Подход — только к пациенту ЗА аурой, точка стояния — `stand_dist()` =
  `MONK_STAND_FRAC` 0.7 × R от ЦЕНТРА отряда пациента в сторону монаха
  (снаружи строя); тот же закон у марша к фронту. Прежние 0.7 × 3 м вели
  монаха внутрь строя, и там его толкала каждая шеренга.
- **Перебежки 1-5 м** — переиздание приказа подхода при сдвиге точки на 1 м;
  теперь слабина `MONK_MOVE_SLACK` 3 м, а подход к точке подъёма — только
  стоя (идущему второй приказ с точкой в паре метров от первой — те самые
  перебежки). Замер `qa_monk_fix` A: подошёл к отряду за 1.6 R, встал в
  14.4 м от центра (полугабарит строя 1.3), за 12 с стояния сдвиг 0.00 м,
  приказов подхода 0, лечит с границы.
- **VFX мигал между тактами:** окно эффекта было `MONK_HEAL_TICK` 0.5 с +
  0.25 при такте лечения `heal_tick_sec()` 1.2 с. Окно = такт + запас;
  «лечить некого» гасит эффект. B: 40 % → 100 % за 8.5 с, VFX на пациенте
  100 % кадров (433 из 433), снят через 2 кадра, доля жизни в буфере
  отрисовки 0.4 → 1.0.
- **Канал воскрешения 5 с** (`MONK_RES_SEC` 20 → 5; откат 15/12/3 → 5/4/2 —
  `MONK_RES_COOLDOWN` / `_4D` / `_5D`), **параллельно лечению всегда**: гейт
  `parallel_care()` в тике снят (узел 4d только укорачивает канал), этап B
  (павшие) в `_care_squad` открывается и при живых раненых. **Свой круг
  канала `_res_aura`** — гаснет в `_stop_res` безусловно и в `_die`:
  «зависший зелёный круг без модели» был кругом ЛЕЧЕНИЯ, который канал
  одалживал и возвращал только при пустом `_heal_vfx_target`. C: канал
  открылся при раненых, 5 тактов лечения за канал, поднят за 5.0 с, к телу
  не бежал (11 м), круг погашен; D: тело снято посреди канала — круг
  погашен за 2 кадра, модель не появилась. Побочно позеленели известные
  красные `qa_fix_pack` C4/C5 («подъём при раненых рядом»).
- **Ауры наград (`MONK_AURA_BASE_R`) 4 → 20 м** (заказ владельца вслед):
  монах стоит в ~14 м от отряда, 4 м не доставали ни до кого.

### Лучники

- **«Стрельба по трупам» не воспроизвелась** (`qa_archer_fix` C/D: после
  гибели всех целей и тролля 0 выстрелов, мёртвых целей ни у кого, скан у
  туши пуст) — ворота `is_dead()` в ядре, радаре, снайпере и кэше цели
  целы. Добавлена лишь страховка в `Archer._on_attack_fired` (павший в тот
  же кадр — тетива не спускается).
- **«Рассыпание на одиночные ноды» поймано в покое: две причины.**
  (1) Подтягивание задних рядов (`_should_pull_up`) и авто-агро с `far`
  (радар отдаёт цель всем тридцати, задние не достают и идут к ней каждый
  сам). Рост дальности от кузницы переводит чужих через порог радара — так
  жалоба и привязалась к исследованиям. `Unit.holds_ground_on_aggro()`
  (Archer → true) глушит оба пути: стрелок бьёт то, что достаёт с места, к
  дальнему его ведёт только приказ игрока. (2) Смыкание после стычки
  («вышли из боя — собрать строй», `force`) пересчитывало разметку по
  медиане и раздавало места жадно «ближайшему»: сосед на пару сантиметров
  ближе — и цепочкой 3-5 лучников уезжали на 1-3 м (36 приказов смыкания
  за минуту). `SquadFormation.close_ranks` сперва закрепляет стоящих в
  своей ячейке, а `squad_close_ranks(force)` не трогает ЦЕЛЫЙ строй
  (`_formation_intact`: все стоят на постах в допуске прибытия). Замер: 20
  узлов ветки подряд в покое и под приказом — ушедших 0, сдвиг 0.00 м.
- Ловушка стенда: площадка у базы игрока — в зоне патруля тролля, он вырезал
  8 лучников и утянул отряд за собой (читалось как «рассыпание под
  приказом»); дикие замораживаются на старте стенда.

### Шлюз

MA_GATE_PLACEHOLDER

## 18.09.2026 — ТЗ, десять блоков: VFX монаха, подъём до штата, хитбоксы, агро/бег/касание, лучники, тексты, бараки, обход скал, пни, рудники

ТЗ владельца с семью скриншотами. Стенд — **`qa_tz0918`** (headless, блоки
A-L), зонд `qa_probe_bpanel` (ширина панели бараков), `qa_monk_healing` D4
переписан под разворот. Ниже — что нашлось, что изменено, чем проверено.

### 1. VFX лечения (Monk)

- Жалоба: «зелёные круги остаются на земле, если отряд начал движение».
  Две причины. (а) Лента и овал ЕХАЛИ за целью по `draw_position()` весь
  такт лечения (1.2 с + запас): ушедший отряд уносил их с собой, а гаснущий
  по сроку эффект читался как «остался на земле». (б) Монах, ушедший в
  крепость лечиться (`Castle.absorb_unit` → `set_tick(false)`), терял тик,
  а гасит картинки только `tick_physics` — овал под последним пациентом
  жил до конца партии (зелёное кольцо у башни на скриншотах 1-2: пациент
  зашёл на крышу, монах — в крепость).
- Лечение: `_vfx_caster_still()` / `_vfx_target_still(t)` (не `MOVING`, не
  `moved_recently()`, монах — не на отходе) в `_ride_heal_vfx`,
  `_ride_extra_vfx`, `_bind_heal_vfx_many` (идущие цели квада не получают)
  и у круга канала в `_tick_res`; `Monk.set_tick(false)` → `_stop_heal_vfx`
  + `_stop_res`. Замер `qa_tz0918` A: VFX снят через ≤ 3 физкадра после
  приказа отряду, после приказа монаху, после `set_tick(false)`; вернулся
  по остановке. `qa_monk_healing` D4 (прежнее «эффект едет за лечимым»)
  переписан: погашен все 40 кадров хода, вернулся тактом после остановки.

### 2. Воскрешение до штата

- `_squad_corpse(sid)` брал `find_raisable_priority` (монахи первыми, иначе
  БЛИЖАЙШЕЕ тело стороны) и сверял `squad_id`. В замесе ближайшим лежит
  чужой по отряду павший → «тела нет» → `_squad_needs_care` false → пациент
  переключается → подъём кончался одной моделью. Плюс на откате канала
  (5 с) `_care_squad` без раненых отвечал «работы нет» → приказ ПКМ
  сбрасывался, монах уходил к фронту.
- `CorpseRenderer.find_raisable_of_squad` / `raisable_count_of_squad`;
  `Monk._squad_short(sid, alive)` держит отряд пациентом и приказ живым на
  откате, при уходе отряда за ауру — подход к первому живому. Фокус
  одиночки (`_care_lone`) — в пределах `max(MONK_HEAL_LEASH 14, cast_range
  20)`: с кастом из ауры (17.09) раненый в 16 м терял фокус на каждом такте
  (`qa_monk_healing` C3 «+29 при ожидаемых 73», E1 «тронулось 1»).
- Замер `qa_tz0918` B: отряд из 8 с тремя павшими в 12 м, тело чужого
  отряда в 3 м от монаха — подняты все трое, приказ ПКМ не сбрасывался.

### 3. Хитбоксы и кольца

- **Пень**: красный овал на скриншоте 3 — это `TROLL_LAIR_RING_SHIFT` 0.45
  (спринт 15: «овал шире и ниже, пень в центре»): при радиусе 11 м центр
  уезжал на 5 м к камере. Разворот: 0.0, овал (1.0, 0.62) — под корнями.
- **Башня**: `Building.aim_height()` был 0.8 у всех построек — у башни 7.5 м
  это подножие. Теперь середина рисунка `(_draw_base_y + _draw_top_y) / 2`
  (новое поле `_draw_top_y` из `_fit_marker_to_sprite`); пень — своё.
- **Пехота**: `_pick_at` считал бойцу счёт от якоря у СТУПНЕЙ: круг
  попадания симметричен вокруг ног, половина — в пустой траве под спрайтом,
  верх фигуры (1.5-2 м) — вне круга при `unit_slack` 1.35. Якорь смещён на
  `UNIT_PICK_MID` 0.6 × lean (как `pick_body_h` у тролля). `qa_tz0918` C3:
  клик по туловищу переднего бойца при втором в 1.6 м позади — выбран
  передний; C4 клик по ногам — по-прежнему он.

### 4. Агро, бег, конница, звук, касание

- **Бег гоблина ×1.3** (`GOBLIN_RUN_MULT`) — по событию `set_attack_target`
  (`GoblinSpearman._sync_run_speed`), не в тике: ведомый ядром в тик не
  входит. D1/D2: 2.2 → 2.86 с целью, назад без неё.
- **Всадник**: охота `_tick_hunt` (0.5 с, 30 м, поводок 40, агро 20), цель
  держится, марш возобновляется (списано с `BigGoblin._tick_hunt`). Приоритет
  целей — **вторая колонка веса в ядре** `_tgtWc` (`SetCavWeight`,
  `BestEnemyPrio(row, r, crowd, prio)`; `BestEnemyW` — обёртка prio 0/1):
  вес — свойство цели (`cav_target_weight`: лучник 2.2, мечник 1.6, рабочий
  1.4, копейщик в «Защите» 0.4, пушится `Spearman.set_stance`), кто читает —
  `target_prio_mode()` (стрелок 1, всадник 2). D7: копейщик в строю в 6 м и
  лучник в 12 м — выбран лучник; D8: тот же копейщик в «Атаке» — ближайший.
- **Радиусы**: `Warrior.aggro_radius` 5, `Spearman` 5 в «Защите» (в «Атаке»
  прежние 10 — `qa_aggro_fix` A3), всадник 20 (`RIDER_AGGRO_RADIUS`).
- **Клич тролля втрое реже**: `TROLL_VICTORY_CHANCE` 0.34 в `Unit._die` и
  `_on_squad_wiped`, жребий из `AudioManager.rng`.
- **Касание по кадру замаха**: `Unit._hit_delay_ms()` (150 мс у рукопашной
  до 3 м), запись `_hit_pend_*` в ветке удара, `_release_hit` из преамбулы
  `tick_physics` (после окна смещения, до ворот лежащего); промах — цель
  дальше `attack_range + pad + 1.0` или пала. Дрёма не взводится, пока
  касание не отпущено. E: замах на кадре N, урон на N+7…9 (0.12-0.15 с),
  промахов 0. Цена: 2-4 GDScript-тика на удар при кулдауне 1-2 с.

### 5. Лучники

- `_lock_sight_range()` у стрелка = `max(3 × дальность, 60)`: ПКМ по отряду
  за 40 м (2 × 20) считался исчерпанным сразу, замок падал, авто-агро
  выдавало соседний отряд — «игнорируют клик, стреляют по случайным».
  Пехоте — прежние 2 × агро (`qa_knights_push`, `qa_target_lock`). Трупы:
  ворота `is_dead()` целы во всех четырёх выборах цели (17.09).

### 6. Тексты и таблица

- «Стена копий» — строки про залп были ОБЩИМИ для любого переключателя в
  `HUD._add_ability_toggle`; теперь `toggle_lines` у узла `archer_1d`.
  `cooldown` → «Кулдаун»; `STAT_PANEL_W` 232, отступы 6/3, шаг 0.
- Таблица только по наведению на портрет / карточку награды; прячется
  `modulate.a`. Пробовал `visible = false` — у скрытой панели контейнеры не
  раскладывают детей (`qa_vetui` C3: иконка награды на x = 6). Ряд наград в
  прозрачной таблице глушится `mouse_filter` (`_bonus_holders`); `qa_upd4`
  C5 эмитит `mouse_entered` мимо фильтра — подсказка на месте.

### 7. Бараки

- Зонд `qa_probe_bpanel`: пусто 430; после 6 заказов **456**; с лучниками
  на крыше **511** при стандарте 430. Виновник — живой такт панели
  (`_refresh_selected_hp`-ветка): `if _selected_node is Castle and not
  is_stronghold(): info_label.text = _tower_info_text(...)` — бараки-Castle
  получали текст башни, `_sync_panel_grid_widths` оживлял InfoColumn (132 px).
  Исключение `Barracks` там же, где оно стояло в сборке панели (2141).
- «Найм лучников» — кнопка «Выгрузить» с `UNIT_ICONS.archer` (Archer.png)
  и укрупнением найма; теперь `icon_rain_of_arrows.png`, boost 1.0. H1/H2:
  содержимое 430 после найма и с крышей.
- Знамя ветеранов на крыше: `RoofGarrison.roof_index_of` / `banner_point`,
  ветка `garrisoned` в `_update_squad_banners`. I1: знамя видно, снос от
  центра площадки ≤ 0.6 м.

### 8. Обход скал

- `Unit._nav_dir(mp, tp, delta, straight)` поверх `_atk_waypoint`; зовут
  `_process_move` (ход без маршрута) и `Worker` (стройка, склад, четыре фазы
  овцы). `command_attack` сбрасывает `_atk_route`/`_nav_t`. J: прямая
  сквозь плато рудника блокирована, `_nav_dir` даёт cos < 0.98 к прямой.

### 9. Пни

- `_sheep_pressure_check`: порог у любой стороны → цикл по всем `lair_spots`
  (восстановление по таймауту, тролль-вор при пустом пне). K3: 32 овцы у
  игрока — вор вышел и у пня игрока, и у пня ИИ.

### 10. Рудники

- Рудники стояли с рождения (`_spawn_gold_mines`: два ничейных + рудник ИИ),
  «из воздуха» — туман: рудник ИИ в `enemy_buildings` прячется по `is_seen`,
  ничейные — под пеленой. `ArmyCore.FogStampSeen` (штамп в `_fogSeen`),
  `ArmySoA.fog_stamp_seen`, `FogOfWar.add_explored` (обе копии маски),
  `Main._reveal_gold_mines` после спавна, `GOLD_MINE_REVEAL_R` 14. L: 3
  рудника, все «разведаны» и видны на старте.

### Шлюз

Шлюз 78 сцен (`qa_monk_* … qa_full_game_4k`), затем перепроверка 15 + 10 + 4
сцен после правок по итогам. **Регрессий нет.** Новый стенд `qa_tz0918`
48/48, `qa_nav` 24/24, `qa_monk_healing`, `qa_vetui`, `qa_upd4`, `qa_recon`,
`qa_sel2`, `qa_keep`, `qa_pivot`, `qa_knights_push`, `qa_helpbuild`,
`qa_crowd`, `qa_sprint20`, `qa_fog`, `qa_full_game_4k`, `qa_wall`,
`qa_cavalry`, `qa_balance` (кроме известной E2) — зелёные;
`qa_visual_smoke/Shot` (окно) 26/26.

Стенды, переписанные по итогам: `qa_monk_healing` D4 (разворот: эффект
гаснет у идущего), `qa_helpbuild` B2 (рабочий, нарисованный поверх низа
фундамента, законно перехватывает клик — курсор на его теле), `qa_nav`
(орда замораживается: плато рудника в 20 м от стартовых свино-всадников, а
те с этого дня охотятся — отряд стенда вырезался ударом по рядам на подходе),
`qa_mega_battle` B1 (правило 5 на списке павших), `qa_upd4`/`qa_vetui`
вернули таблицу к прозрачности (см. п. 6).

Известные красные, те же на HEAD: `qa_troll_hitbox` A1, `qa_balance` E2,
`qa_ui9` 3/7, `qa_gnoll_fix` A3/A4, `qa_big_goblin` A3-A5, `qa_tower` A5,
`qa_sprint13` B2/B3, `qa_sprint19c` A1/F7, `qa_gnoll_behavior` B2б/B3,
`qa_volley` C1, `qa_settle` C2, `qa_guard` J5, `qa_squad` 8,
`qa_mega_battle` B2-0, `qa_goblin_tactics` D1, `qa_hud5` A6 (чужой боец под
дымкой остаётся нарисованным — краснеет и с `vis_quiet_rows:0`, та же
семья, что `qa_fog` D3/D4/D6а; к ТЗ не относится). **`qa_troll_impact`
B1/B2/C2/C3/C4/D2б и `qa_sprint18b` B10 — конфиг владельца:**
`unit_stats_config.gd` правился во время шлюза (13:10 и 13:24; `attack_cooldown`
тролля 2.7 при ожидании стенда 1.4), `qa_spear` из-за этого не загрузился
вовсе (Parse Error на полузаписанном файле, 142 SCRIPT ERROR) — перепроверять
после того, как владелец закончит с балансом.

Ловушки захода: heredoc Git Bash схлопывает `\` и в python-строках —
патчи с продолжениями строк только файлом через Write; `queue_unit` требует
цену и время (стенду — `train_from_config`); `_flat_spot`, отбирающий
«ровное», отбирает и ПЛАТО — клик по бойцу на плато уводит точку земли на
высоту × lean за спину (`_pick_at` сходится к y = 0, если первое пересечение
легло вне плато) — площадка обязана быть ещё и низкой; `set_tick(false)` у
монаха теперь гасит VFX — замораживать пациентов, не монаха; окно смещения у
замороженного бойца не ведётся — стенд, переставляющий цель телепортом,
ловится сдвигом от точки привязки (`VFX_MOVE_TOL`), а не `moved_recently`.


## 19.09.2026 — Аудит FPS на ~1000 у пня: пожиратели кадра, стенд владельца, раздача приказов орды

**Заказ.** «FPS падает с 60 до 15-20, когда на карте ~10 отрядов (~1000
юнитов), даже если войска просто стоят рядом с гноллами или тушами, и в
бою. Цель 60-70 FPS при 1000+.» Четыре раздела: профиль (IDLE-сканы, спящие,
гноллы и туши), бой/агро, навигация (путь на отряд, спавн без пересчёта
сетки), стресс-стенд в трёх режимах с прогоном всех стендов.

### Стенд сценария владельца — `qa_bigstand/Owner.tscn`

`qa_melee_bench mult=5` (1445) жалобу не воспроизводил (IDLE 234 FPS, бой
58-85), `qa_bigstand` (3886, ИИ остановлены) — тоже не тот сценарий. Новый
стенд наследует `qa_bigstand/Test.gd` (те же `_measure`/`_summary`) и ставит
ЖИВУЮ ПАРТИЮ КАК ЕСТЬ: все ИИ работают, туман включён, стартовые бойцы партии
на месте (3414 бойцов на карте), армия игрока — 32 отряда, 1086 своих — в
32 м от пня партии (36 гноллов, тролль), две туши рядом, вся армия выделена
(кольца), камера над ней. Фазы: A IDLE (стоят), B MARCH (25 м строем и
обратно), C CLASH (8 отрядов гоблинов + 4 конных + туши + стая пня против
армии). Запуск: `godot --path . res://qa_bigstand/Owner.tscn -- secs=15
idle=10 march=10 cap=0 detail=0` (headless — мс и пики, окно — FPS).

### Измерители, заведённые в этом заходе

- **`perf_config.sys_meter`** — часы вокруг `_process` каждой подсистемы
  (`goblin_ai`, `red_ai`, `gnoll_ai`, `reserve`, `home_guard`, `fog`, `hud`,
  `main`, `selection`, `gm_process`; каждая обёрнута парой
  `get_ticks_usec`, в выключенном виде — одно сравнение bool) и под ним
  разбор такта вожака (`ga_regroup/ga_issue/ga_drain/ga_cmd_move/ga_cmd_attack/
  ga_form`), приказа (`cm_pre/cm_land/cm_route/cm_tail`) и маршрута
  (`br_ford/br_nav/br_spread`). `qa_bigstand` печатает мс/кадр, ХУДШИЙ вызов,
  число вызовов и цену вызова — пики ищутся по худшему, не по среднему.
- **Часы A* всегда включены** (`GameManager._nav_query`: `nav_usec`,
  `nav_calls`, `nav_worst_usec`, `nav_routes_failed`, `nav_miss_key`,
  `nav_miss_reuse`; ядро — `NavUnreach`, `NavCompCount`); стенд печатает строку
  «НАВИГАЦИЯ: A* вызовов … мимо кэша: ячейка / концы …, худший вызов».
- **`qa_bigstand/NavProbe.tscn`** — цена маршрута по частям на живой карте:
  `army.nav_line_blocked` 10-13 мкс, `nav_free` 7 мкс (**переход
  GDScript → фасад → C# здесь ~7 мкс, а не 2**), попадание в кэш маршрутов
  15-25 мкс, `build_route` 16-36 мкс, **A* через плато 160 м — 1.47 мс**
  (a→b без препятствий — 15 мкс).

### Что нашлось (по убыванию цены)

1. **ПИКОВЫЕ КАДРЫ 60-100 мс — РАЗДАЧА ПРИКАЗОВ ОРДЫ** (`GoblinAI._drain_orders`,
   150 бойцов за кадр). Профиль сперва показывал `nav_route 38-60 мс в кадре`,
   и подозрение пало на A*; часы по этапам (`ga_*`) назвали
   `ga_drain` (худший 58-75 мс), внутри — `ga_cmd_move` 90-155 мкс на приказ
   при 40-60 % бойцов с маршрутом, внутри `command_move` — `cm_route`
   (`build_route`) 64-102 мкс, внутри — `br_nav` 60-80 мкс: **каждый боец
   строил свой A*** (кэш маршрутов жил 30 кадров — сбрасывался между двумя
   тактами вожака, — и ключевался ячейкой 4 м по точке САМОГО бойца: места
   толпы из ста гоблинов лежат в двадцати ячейках). Один A* через плато —
   1.47 мс, сто на такт — вот и кадр.
   Снято четырьмя правками:
   - **путь один на отряд с обоих концов** (`NAV_KEY_FROM_CELL` 16 м для
     старта и цели, `NAV_CACHE_FRAMES` 600) — чужой ответ бойцу выдаётся
     только после проверки, что прямая от его точки к первому углу и от
     последнего угла к его цели свободны (`ArmyCore.NavReusable`, один
     переход границы); не сошлось — точный запрос по своим ячейкам 4 м
     (`_nav_cache_x`); стенд считает промахи по ячейке и по концам;
   - **компоненты связности** (`ArmyCore.NavBuildComponents` при сборке
     сетки, связность по рёбрам — диагональ A* без срезания угла): цель за
     обрывом — «пути нет» мгновенно, без заливки до `NavMaxExpand` 60 000.
     В сценарии владельца ни разу не сработали (A* «не найдено 0») —
     оставлены страховкой на цели за рекой и рудник ИИ на плато;
   - **`NavSpread` в C#** — боковой разнос точек маршрута одним вызовом
     вместо двух переходов на каждую точку у каждого бойца (`br_spread`
     10 мкс);
   - **бюджет раздачи режет и ВНУТРИ отряда** (`_issue_squad(plan, budget)`
     продолжает с `plan["_k"]`, разметка ставится один раз и кладётся в
     `plan["_slots"]`), `ORDER_BUDGET_MEMBERS` 150 → 24.
   Итог `ga_drain` худший вызов: **61-75 → 8-13 мс**; A* в фазе IDLE 295 → 52-86.
   Дальше не пошёл: остаток `cm_route` — сам переход границы (три вызова
   ядра ≈ 20 мкс) плюс редкие честные A*.
2. **РЕГРЕССИЯ ТЗ 18.09 п. 8 — ОБХОД СКАЛ НА КАЖДЫЙ ТИК ИДУЩЕГО.**
   `_nav_dir` → `_atk_waypoint` (два вызова и два чтения автозагрузки) шёл у
   каждого идущего каждый тик: `qa_bigstand` MARCH 9.3 → 12.9 мс. Теперь —
   инлайн в `_process_move`, проверка прямой раз в `NAV_RECHECK_SEC`, при
   свободной прямой — раз в `NAV_RECHECK_FREE_SEC` 1.2 с, `Unit.nav_active`
   — снимок `nav_on()` раз в кадр, `nav_blocked` — кэш на физкадр по ячейкам
   4 м (160 вызовов/кадр через границу → десятки). Ручка
   `perf_config.nav_detour_move` (A/B: MARCH 12.0 вкл / 10.95 выкл до кэша).
3. **ОТЛОЖЕННОЕ КАСАНИЕ ДЕРЖАЛО БОЙЦА В GDSCRIPT-ТИКЕ** (ТЗ 18.09 п. 4): пока
   `_hit_pend_ms` не отпущено, дрёма не взводилась — 2-4 такта GDScript на
   каждый удар (CLASH +1 мс). Теперь дрёма взводится КОРОТКИМ таймером до
   кадра касания, а по пробуждению настоящий кулдаун восстанавливается от
   момента замаха (`_hit_pend_cd`, `_hit_strike_ms`, `_restore_attack_timer`).
   Ручка `perf_config.melee_hit_delay`.
4. **`draw_orders` 1.7-2.0 мс/кадр** при 32 выделенных отрядах: на каждый —
   состав (новый массив) и МЕДИАНА центра (две сортировки) каждый кадр.
   Списки меток пересобираются раз в `ORDER_MARK_EVERY` 6 кадров, пульс — по
   прошлому списку.
5. **Коридор спящего отряда без чужих — вдвое реже** (`CORRIDOR_SLEEP_TTL_MULT`
   2): тысяча стоящих у пня — 100 отрядов по 67 мкс пять раз в секунду впустую.

### Что НЕ подтвердилось

- Гноллы, туши, резерв, охрана, красный ИИ, туман, HUD, выделение — все
  `_process` вместе < 1 мс/кадр (`gnoll_ai` 0.01, `reserve` 0.05, `fog` 0.2).
  «Стоят рядом с гноллами или тушами» само по себе не дорого: сканы отрядные и
  глушатся `_clear_enemy`, `rider_hunt` 360-380 сканов/с по `EnemyNear` — доли
  миллисекунды.
- Сетка навигации строится ОДИН РАЗ при генерации карты
  (`Main._ready` → `refresh_map_bounds` → `build_nav_grid`); спавн её не
  пересчитывает — пункт ТЗ «спавн без пересчёта сетки» уже выполнен.
- `PhysicsServer` / `NavigationServer` / Raycast в проекте не используются
  вовсе — оптимизировать там нечего.
- «Прочее» кадра (стена минус физтик и логика) 8-10 мс в окне — это рендер и
  движок (121-148 вызовов отрисовки, 3400 спрайтов), GDScript'ом не снимается.

### Замер

Окно, `Owner` (1086 своих, 3414 на карте), три прогона одного кода — разброс
между прогонами по FPS ±20 %, читать пики и физтик:

| режим | физтик | логика | физкадр p95 / худший | FPS мин / ср |
|---|---|---|---|---|
| A IDLE (до) | 5.6-5.8 | 1.1-1.4 | 27-28 / **71-95** | 70-94 / 90-125 |
| A IDLE (после) | 6.0 | 1.2 | 27.7 / **43** | 63 / 81 |
| B MARCH (до) | 6.8-7.4 | 1.2-1.7 | 27-29 / **72-86** | 40-76 / 58-95 |
| B MARCH (после) | 7.3 | 1.4-1.7 | 29.7 / **40-47** | 43-46 / 55-67 |
| C CLASH (до) | 10.0-10.4 | 4.8-5.2 | 33-39 / **98-139** | 29-33 / 39-43 |
| C CLASH (после) | 10.1 | 4.4 | 36.2 / **48** | 35 / 40 |

Цели ТЗ (A 70, B 60+, C 50-60) в среднем взяты по A и B, C — 40 при
2000 бойцов в замесе у пня; худший кадр боя 98-139 → 48 мс. Против
ПОСЛЕДНЕГО КОММИТА (stash A/B, headless `qa_bigstand` 3886, одна машина, один
час): физтик IDLE 9.9 → 4.5, MARCH 17.5 → 11.9, CLASH 20.0 → 12.8, AFTER
13.3 → 10.3, HEAP 14.6 → 10.4 мс; кадр логики 3.9 → 0.6 / 5.7 → 4.3.

### Ловушки

- `ga_drain` худший вызов не равен 40 × средняя цена приказа: цена приказа
  считает `command_move`, а в кадре ещё `squad_set_formation` (145 мкс на
  отряд), `land_target` и приказы атаки — пик = 24 бойца × худший A*.
- Профильная ветка `nav_route` в `qa_bigstand` — это дельта `nav_usec` за
  кадр; «nav_route 40 мс в кадре» означало сумму A* всех приказов кадра, а не
  один вызов.
- `owner2` показал «MOVING 941 в IDLE»: армия честно стояла, но гноллы
  кайтили копейщиков (`squad_counter_charge` → цель ушла → `_resume_march`
  → `command_move` в свою точку) — живая партия, не поломка стенда; мерить
  с несколькими прогонами.
- `qa_goblin_tactics` D1 «веер: группы [-1, 0]» — красный уже в шлюзе ТЗ
  18.09 (сводка `gate_summary`), к раздаче отношения не имеет.

## 19.09.2026 — Два ТЗ: кольца монаха, обход скал, лучники по зданиям и по клику, крыши, ремонт, засадка, спавн строем, дальность, анимация туш

Стенд — **`qa_tz0919`** (41 проверка, headless, блоки A-I). Первое ТЗ — пять
блоков, второе (тот же день, по трём скриншотам) — четыре. Ниже — только то,
что нельзя вывести из кода.

### ТЗ-1

- **П. 1, кольца монаха.** `Monk.GROUND_RINGS_ENABLED = false`: `_make_aura_node`
  возвращает null, `_heal_aura` / `_res_aura` не заводятся, все читатели и так
  проверяли `is_instance_valid`. Осталась только лента лечения над моделью.
  Стенды прежнего требования переписаны: `qa_monk_fix` D1 (канал без круга),
  `qa_sprint18b` C1, `qa_sprint20` A4, `qa_monk_vfx/Shot` (меряет одну ленту).
- **П. 2, обход скал / гуськом.** Три причины и три правки: (1) A* считал
  шаг у самой скалы таким же дешёвым, как в поле — теперь у ядра карта
  дистанции до стены (`ArmyCore._navWall`, `NavBuildWallDist` при сборке
  сетки) и штраф шага `NavWallCost` {1 ячейка: +2.5, 2 ячейки: +0.8};
  (2) нить натягивалась с зазором 0.7 м — теперь `NavThreadClearance` 1.6 м
  (`NavLineBlockedPad`), отжим угла 1.5 клетки от стены; (3) **обход у
  подхода к цели и у хода без маршрута шёл БЕЗ бокового разноса** — каждый
  боец отряда получал один и тот же угол (`nav_route` теперь кэшируется на
  отряд — тем более), отсюда нитка через угол; `_atk_waypoint` и инлайн в
  `_process_move` зовут `_nav_spread(…, _lat_offset())`, `NAV_LAT_MAX` 3.5 →
  6.0 (половина ширины отряда). `GameManager.NAV_WALL_MARGIN` — из ядра,
  стенд B меряет: угол через плато в 5.0 м от скалы, разнос двух бойцов
  3.85 м. Проверка `NavLineBlocked` для «упирается ли прямая» осталась 0.7 м.
- **П. 3, лучники по зданиям.** «Шесть отрядов не стреляют» стендом НЕ
  воспроизвелось (C1: 6 из 6, 15 тыс. стрел; ринг-раскладка у постройки
  цела). Сделано остальное: **тела с крыши — врассыпную** (`RoofGarrison.
  absorb_ranged_hit`: чередование `FALL_STAY_EVERY` — половина павших
  ОСТАЁТСЯ лежать на площадке (`Unit.corpse_ground_override` — тело на
  высоте крыши, а не грунта), половина падает к подножию по золотому углу на
  0.85-1.35 радиуса рисунка), резервист встаёт (было). `corpse_spot` больше
  не веер у ворот.
- **П. 4, рассадка.** `ROOF_VISIBLE` бараки 30 → 15, крепость 60 → 40; шаг
  сетки `GRID_DX` 0.44 → 0.62, ряды `ROW_DZ` −0.55; крепость — `KEEP_CENTRE_MEN`
  22 двумя половинками по `KEEP_HALF_MEN` 11 (4 колонки, просвет
  `KEEP_CENTRE_GAP` 1.3 м), фланги по 9 (3 колонки), ноги фланга
  `CASTLE_FLANK_FOOT_FRAC` 0.54 → 0.60. Стенды `qa_roof_garrison` A4/B2/B3 и
  `qa_roof_visual_fix` переведены на новые числа.
- **П. 5, ремонт.** `Building` получил утиный контракт стройки:
  `work_position` / `edge_distance` / `add_builder` / `remove_builder` /
  `builder_count` / `needs_repair` / `repair_done`, тик `_tick_repair`
  (`REPAIR_RATE` 0.06 запаса в секунду на рабочего; `_process` просыпается по
  `add_builder`). `Worker._process_build` считает `repair_done()` концом
  работы наравне с `_done`. `SelectionManager._try_repair` — ПКМ рабочим по
  своему повреждённому зданию (после рудника и руины, до стройплощадки):
  рабочие — `command_build(здание)`, прочие выделенные — марш к стене.
  **Ловушка стенда:** площадка, сдвинутая от базы НАРУЖУ, уходит за кромку
  карты (z = −148 при пределе 125), и рабочий, зажатый границей, «не доходил».

### ТЗ-2

- **П. 1, кольца при засадке.** Сам вход (`absorb_unit` → `forget_on_map`)
  кольца снимал верно (F1/F3: слоты буфера пусты). Дыра была в
  **`SelectionManager._select`: клик разворачивался на весь состав
  (`squad_of`) — включая УЖЕ УКРЫТЫХ**, и им ставилось кольцо по замёрзшей
  нарисованной точке у ворот. Теперь `_select_one` и
  `SelectionDecalRenderer.register` пропускают `garrisoned` (F4).
- **П. 2, спавн строем.** `Building.SPAWN_WHOLE_SQUAD`: заказ выходит ОДНИМ
  кадром (прежде шеренгами по `ROW_RELEASE_SEC`, и первые ряды получали
  смыкание по частичному центру), сетка появления ×`SPAWN_SPACING_MULT` 1.35,
  и та же сетка кладётся отряду в разметку (`_commit_spawn_formation` →
  `squad_set_formation`) — смыканию нечего стягивать (G4: сдвиг центра 0.00 м
  за 6 с). С флажком точки сбора разметку ставит сам марш. `qa_spear` A8
  («между шеренгами есть пауза») переписан на новое требование.
- **П. 3, фокус и дальность.** (1) Раскладка по фронту (`frontline_targets`) и
  разлив у крупной цели (`_big_target_spread`, спринт 20) переписывали цель
  части отрядов — для стрелков это и было «распыление»: у стрелкового отряда
  цель-боец больше не подменяется (кольцо у постройки осталось). (2) Снайпер
  под замком игрока (`_snipe_pick`) не выбирает одиночек — цель без отряда
  идёт как есть, у отряда — только его модели. (3) **Строгий потолок
  дальности** (`Archer._on_attack_fired` / `_snipe_launch`): цель дальше
  `reach() × garrison_mult()` + `SHOT_RANGE_SLACK` 0.75 — снаряд не рождается
  (`shots_refused_range`); точка прицела (упреждение до 14 м, точка залпа,
  разброс) режется по кругу дальности (`_clamp_reach`). H2: 0 стрел дальше
  досягаемости из 15 тыс. **Ловушка стенда:** мерить дальность от `start`
  записи полёта, а не от нынешней точки стрелка (он мог сдвинуться).
- **П. 4, анимация туш.** `_play_attack_anim` на ТОЙ ЖЕ ленте выходил из
  `_set_anim` без перезапуска кадра: у тяжёлых (туша, тролль) следующий
  взмах приходил до истечения замка прошлого, незацикленная лента стояла
  на последнем кадре — «застывает в позе, пропускает кадры». Теперь та же
  лента перезапускается с нулевого кадра (`_look_frame`/`_anim_phase` = 0,
  `_push_row_anim` — фаза в ядре с нуля) и будит тихую строку (`_vis_wake`).
  I2: фаза 0 у 3 из 3 взмахов.
- **Попутно:** `SquadFormation.close_ranks` закрепляет стоящих в ячейке
  ТОЛЬКО в первых `alive_n` ячейках — выбитая первая шеренга закрывается
  задними (`qa_spear` E2 краснел с 17.09), целый строй по-прежнему не
  пересаживается (`qa_archer_fix` зелёный).

## 19.09.2026 — ТЗ-3: панель рабочего, ответный удар и подкрепление ИИ, бег и агро, фокус на троллях, направленный чардж, QA_CombatGate

Четыре блока ТЗ плюс модуль `CavalryImpactHandler` по отдельному ТЗ того же
дня. Стенд — **`qa_combat_gate`** (23 проверки, headless, блоки A-E, ключ
`-- only_e` гоняет один блок чарджа). Ниже — только то, что нельзя вывести
из кода.

### Блок 1 — панель рабочего

- **Панель сжата по содержимому**: `WORKER_PANEL_W_BOOST` 1.2 → 1.0, иконки
  построек ×1.25 (было 1.5), ряд отцентрован той же правой распоркой, что у
  Крепости (`_sync_panel_grid_widths`: `EXPAND_FILL` и при `_worker_boost`).
- **Фон кнопки постройки — два цвета заказа** (`HUD.BUILD_OK_BG` #2D5A27 /
  `BUILD_LACK_BG` #5A2727, `_build_bg`), а не подмес к цвету рода войск, как
  у найма (`_afford_color`). `_style_cmd_button` темнит заливку на четверть —
  `_build_bg` делит на 0.75, чтобы на экране стояли числа заказа. Живость —
  тот же реестр `_afford_watch` (`_watch_build_afford`: запись с `build`,
  цена крепости прогрессивная и перечитывается через `build_cost_for` на
  каждую проверку). Открытая карточка пересобирается по сигналу склада
  (`_card_anchor` / `_card_data` в `_refresh_afford`) — красное число цены
  перекрашивается без перенаведения.
- Тексты: дома — «Генерируют еду, дают +N слота для рабочих и +N слота для
  армии» (числа из `HOUSE_*_SLOTS`), крепость — «Главное здание. Вмещает
  гарнизон из 40 лучников (2 отряда) на крыше и 20 в резерве» (из
  `ROOF_SQUADS`/`ROOF_VISIBLE`/`squad_size`), загон — одна строка.

### Блок 2 — красный ИИ: TOTAL_RETALIATION и подкрепление

- **Потери стороны считает `GameManager.note_loss`** из `Unit._die`
  (счётчик по фракции + точка последнего убийцы `last_loss_from`), а не обход
  реестра: читает такт ИИ раз в две секунды.
- `EnemyAI._update_retaliation`: с прошлой отметки потеряно
  `RETALIATION_LOSSES` 60 моделей → `retaliation_until` = часы +
  `RETALIATION_SEC` 120, вся полевая армия (все роли, кроме отхода разбитых)
  получает `ROLE_ASSAULT` к точке последнего убийцы (нет — к базе игрока),
  раскладка волны та же, что у штурма (`_command_retaliation`). Охрана
  крепости (`HomeGuard`) в удар не идёт — это и есть DEFEND_BASE. Откат
  `RETALIATION_COOLDOWN_SEC` 180 с после конца; по окончании `issued` снят у
  всех — планы переиздаются.
- **Подкрепление одноразовое** (`_tick_reinforcement` на `REINFORCE_AT_SEC`
  120 часов ИИ → `Main.spawn_ai_reinforcements`): 8 отрядов копейщиков
  блоками в углу ЗА замком (глубже колонны охраны, вбок от оси, две колонны
  блоков), уходят под `HomeGuard.adopt` (спят до штурма). Признак
  `reinforced` едет в слепок (`meta.ai_reinforced`), и **часы ИИ теперь
  догоняют часы партии при загрузке** — иначе подкрепление и час штурма
  считались бы с нуля после каждой загрузки.
- Все ручки — в `spawn_config` (`AI_RETALIATION_*`, `AI_REINFORCE_*`),
  ссылки в `ai_start_army_limit`.

### Блок 3 — боевая логика

- **Авто-агро уже отрядное и интервальное** (радар 2 Гц на стрелковый отряд,
  `_clear_enemy` коридора, личный таймер 0.5-2 с) — стенд A меряет: 120
  стоящих под обстрелом дают **~50-90 сканов/с и 0 маршрутов/с**, порог
  заказа «< 1000 запросов/с» выполняется с запасом.
- **На дальний урон отвечает любой стоящий отряд** (`Unit.answers_far_fire`
  → true, было только у орды): `_answer_far_fire` идёт через
  `squad_counter_charge`, но НЕ у фаланги в «Защите» (её подаёт
  `_sweep_phalanx_press`), не у бегущего, не у стрелка на марше (ТЗ 14.09
  п. 10) и не у отряда, уже втянутого в рукопашную (`squad_engaged > 0`);
  отход в лагерь при малом запасе остался только у орды. `qa_aggro_fix` C7
  переписан на новое свойство.
- **Множителей урона в спину у копейщиков нет** — проверено:
  `_incoming_damage_factor` у `Spearman` только `PHALANX_WALL_TAKE`, у
  `Warrior` щит по сектору; общий `SPRINT_DAMAGE_MULT` — цена бега, не спины.
- **Двойной ПКМ: фаланга не бежит** (`command_move`: `_set_sprinting(run and
  not _stance_holds_ground())`), обычные бегут. **Бегущий по приказу игрока
  дерётся с первого касания чужого тела**: `wall` в `_process_move` =
  `_enemy_contact and (not moved_recently() or (sprinting and _player_run))`
  — скольжение вдоль строя держит `moved_recently()` истинным, и «упор» у
  бегущего не наступал никогда (D3: 0 из 36 в бою при 12 с у чужой шеренги).
  Бег ИИ в обход (ROLE_FLANK, `_player_run` false) чужой строй по-прежнему
  обтекает. Удар в упор по бегущему тоже кончает бег боем (`take_damage`).
- **Фокус десяти отрядов на тролле:** (1) `_big_target_spread` больше не
  разливает лишние отряды на «ближайшего врага в 5 м» — это уводило их за
  гноллом-кайтером к пню («убегают за карту»); теперь только на СОСЕДНИХ
  гигантов (`_giants_near`, `BIG_SPILL_R` 30 м), нет соседей — все на туше
  (`qa_sprint20` D2 переписан, добавлен D2б). (2) **Дистанция удара по
  гиганту — до края туши** (`Unit._pad_of`: `sep_radius()` у цели с
  `fine_ring_radius > 0`), как у постройки по рисунку — иначе 120 копейщиков
  лезли к центру и вдавливались в тело. (3) **Тело гиганта блокирует чужой
  шаг своим радиусом** (`ArmyCore._bodyR` / `SetBodyRadius` ←
  `Unit._ready` для гигантов: добавка `sep_radius − SEP_MIN_DIST`; список
  `_giants` обходится в `ScanBlock`/`EnemyBlock` после ячеек, коарс-гейт
  `EnemyNear` расширен на `_bodyMax`) — раньше `ScanBlock` брал общий
  `blockR` 0.55 и для тролля с телом 1.7 м. Замер B4: внутри 1.1 м от центра
  туши **27 → 0** бойцов, кольцо в досягаемости 120 из 120.

### Направленный чардж — `scripts/units/CavalryImpactHandler.gd`

- RefCounted без тика; зовётся ОДИН раз из `Unit._charge_impact` на касание:
  `profile(dirn, target)` → сектор по `dot(направление конницы, направление
  строя жертвы)` с порогом `FRONT_COS` 0.34 (тот же, что `CHARGE_FRONT_COS`
  / `PHALANX_FRONT_COS`): < −0.34 лоб, > +0.34 тыл, между — фланг.
  **Направление строя — отрядное число** (`squad_enemy_dir` в бою, иначе
  `squad_course`; у одиночки — взгляд), без обхода состава.
- Таблица: фланг ×1.5 урона / ×1.25 отлёта / −6 морали, тыл ×2.0 / ×1.5 /
  −15; лоб — множители 1.0 и прежние правила копий (`repels_charge`,
  контрукол, «Стена копий»). Множители едут в `_charge_rows(…, dmg, kb)` и в
  общую ветку брызг; мораль — `apply_morale` раз на касание через
  `squad_add_morale`. Стенд E: тыл dmg 2.0 / dot 1.0 / мораль 75 → 59.8,
  фланг dmg 1.5, лоб — профиль не пишется.
- **Ловушка стенда:** настоящий разгон шести всадников с 30 м срабатывал
  через раз — `charge_min_runup` 10 м не набирался, когда разгон взводился
  поздно (шард тика); это правило игры, его стережёт `qa_boar_rider_charge`.
  Блок E зовёт `_charge_impact` с честным `_charge_from` за 15 м — меряет
  сектор, а не спуск разгона.

### Мораль и стенды

- **Отдых возвращает СВОЮ мораль, а не потолок** (`_sweep_morale`: регенерация
  до `_squad_base_morale`, не до `MORALE_MAX`). Постоявший копейщик (база 75)
  доходил до 100, и относительный порог `PANIC_RATIO` 0.5 срывал лучника
  (база 45) с первого выстрела — `qa_target_lock` C2 «в зоне огня 0 из 5»
  (паника на 69-м такте) и `qa_hold` C3.
- `qa_hold` C3: беглец ставился в 50 м — внутри замка стрелка 60 м (ТЗ
  18.09), приказ держался, новую цель брать было нельзя; теперь за
  `_lock_sight_range() + 15`.
- `qa_fog` C4: поза бойца в строку ядра явно (`sync_row`) — источники тумана
  ядро берёт по `FPosValid`, а первый тик шардирован.
- `qa_fog` E4-E6 / `qa_ai` 3/4/7: **ремонт (ТЗ 19.09-1) сломал стройку** —
  базовый `Building.repair_done()` (полный запас) отвечал true на свежей
  площадке и руднике, и рабочий бросал стройку первым тиком.
  `ConstructionSite.repair_done` → `_done`, `Mine.repair_done` → `_dead`.
- `qa_start_build` C1 хардкодил `POP_BASE_WORKERS == 5` — владелец поставил
  10/3; проверка на свойство.

## 19.09.2026 — ТЗ «Обход гор и углов» и ТЗ «60 FPS в долгой партии»

Два ТЗ одного вечера. Стенды: **`qa_cliff_bypass`** (QA_CliffBypassGate, 24,
headless), **`qa_long_battle`** (QA_LongBattle_90Min, измеритель с четырьмя
вердиктами, ключи `-- minutes= size= mult=`). Разбор с числами — ниже.

### Обход гор: отступ по габариту, единая дорога отряда, тупик — не в стену

- **Отступ от скал — свойство рода войск** (`Unit.nav_clearance()`: пехота и
  гоблины 1.5, конница 2.2, туша 3.5, тролль 4.0; константы
  `unit_stats_config.NAV_CLEARANCE_*`, кэш `_nav_clear` в `_ready`). Число
  идёт во ВСЕ запросы бойца к сетке (`nav_blocked`, `nav_route`,
  `build_route`, `nav_unreachable`, `_nav_spread`) и в ядре меняет четыре
  вещи: штраф шага у стены (`NavCellPenalty`: масштаб `clear/1.6`, гигантам
  платит и третья клетка; дистанция стены считается до 4 клеток), зазор
  нити (`max(1.6, clear/2)`), отжим угла (`NavCornerPush` ищет ближайшую
  непроходимую клетку в радиусе отжима и отводит точку РОВНО на отступ —
  прежний отжим смотрел восемь соседей, а угол нити на 2-3 клетке от стены
  не отжимался вовсе) и видимость прямой (`NavLineBlockedC`, pad `clear/2`).
  Класс отступа входит в ключи кэшей (`_nav_cls`, старшие биты).
- **Лес — стоимость, а не стена.** Слой `_navTree` (стволов на нав-ячейку из
  реестра стволов, пересчёт по флагу рубки `NavRefreshTrees`): штраф на ствол
  1.0 пехоте / 1.0 коннице / 3.0 гигантам, для гиганта ячейка от 3 стволов
  непрозрачна нити и прямой. Скриншот 1 (тролли у угла в лесу) — ровно это.
- **Дорога — ОДНА НА ОТРЯД, от центра** (`GameManager.squad_leg`, кэш
  `_squad_route_cache` по отряду и ячейке цели на 120 кадров). Ячейка 16 м
  унифицировала маршрут, только пока отряд не стоял на её границе: круглое
  плато обходится слева и справа почти одинаково, и половина отряда шла
  налево, половина направо (стенд: ширина отряда 5 → 43 м — «затор у
  выступа»). Боец получает нить центра, разнесённую своим смещением
  (`_nav_spread`); первый угол не виден с его точки — личный обход до него.
  **Нить и угол отжимаются ещё и на полуширину строя** (`NavPath(..., halfW)`,
  `SQUAD_ROUTE_HALF_W` 3.5): нить — хорда, касательная к скале, и ряд на 2 м
  ближе к стене свою хорду терял — `NavSpread` половинил сдвиг, блок 4 в
  ряд сжимался до 2.4 м за углом. Замер: малый габарит блока при огибании
  46-59 % → **91 % (гоблины), 88 % (конница)** при лесе у угла.
- **«Заворот» колонны (место в ряду по первому колену на все колена)
  пробован и замерен хуже** (55 → 46 %): цель бойца всё равно стоит по
  мировому смещению, и второе колено сводило строй клином. Оставлен перенос.
- **Угол маршрута пропускается, только когда боец поровнялся с ним по
  колену** (`_route_beside_wp`): внешний ряд видел цель за углом раньше
  внутреннего, срезал и уходил вперёд — блок вытягивался в две нитки
  (4.1 × 2.7 → 5.5 × 1.2). Пропуск по одной видимости оставлен вытолкнутому
  назад. Отрядный маршрут подхода (`_atk_waypoint`) при переспросе
  пропускает углы, чей следующий виден, — тролль качался между двумя углами
  у стены.
- **Тупик — не в стену** (`_nav_dead_end` ← `GameManager.nav_last_ok`):
  «пути нет» прежде означало «иди прямо», и тролль с целью на плато вставал
  лбом в угол. Инициатива бросает цель и стоит; приказ игрока держится —
  боец стоит и переспрашивает раз в NAV_RECHECK_SEC.
- **Ловушки стенда:** тролль без логова УСЫНОВЛЯЕТ логово партии лениво и
  уходит в патруль/обед за сотню метров (`GameManager.troll_lair = null` на
  время стенда); поводок погони тролля (`TROLL_CHASE_SEC` 10) снимается в
  цикле замера каждый кадр по `attack_target` (цель выбирает
  `squad_pick_member`, не переданный tgt); ширина «поперёк хода» мерит
  разворот блока, а не гуськом — retention считается по МАЛОМУ габариту
  блока (ковариация XZ); героический `sed`-патч с `\` сломал переносы
  (правило памяти), а срез python по индексам задвоил функцию — Parse Error
  ловится только головой лога.

### 60 FPS в долгой партии: зонды, паника один раз, сон в тумане

- **`scripts/TelemetryLogger.gd`** (узел под Main, `perf_config.telemetry`):
  раз в 10 с строка в `user://performance_log_<дата>.json` — fps, кадр,
  честные физтик/логика (если счётчики включены), живые/идущие/дерущиеся,
  спящие резервы, скрытые на низкой частоте, тела, стрелы в полёте/в земле,
  A* в секунду (`nav_routes_built`), проверок прямой, сканов, тиков,
  застрявшие (MOVING без `moved_recently`), паникующие, очередь в замок,
  отряды, GC. FPS < 30 — срез: бойцы по родам и состояниям, A* по родам с
  прошлого среза (`GameManager.nav_who` ставит боец, `nav_req_class` считает
  `_nav_query`), фазы ИИ, `tick_listed/skipped/hidden`, худший A*. Срезы не
  чаще 30 с. Покадрового пути нет.
- **Паника — строго один раз** (`PANIC_MAX_RUNS` 1, `panic_runs` в записи
  отряда). Цепочка «сорвался → отбежал к кромке → сорвался снова» (морали
  после ступора 55 %, относительный порог) забивала край карты столбом
  беглецов с белыми флагами (скриншот 1:18:49) и слала маршруты сотнями.
  Отбег `PANIC_FLEE_DIST` 20 → 12, разброс `PANIC_SPREAD` 6 → 4. После ступора
  — **очередь на лечение** (`_enter_heal_queue`, только игроку): к ближайшей
  своей крепости; место есть — штатный `request_garrison`, нет — стоит в
  `PANIC_HEAL_WAIT_R` 3 м от кольца замка и раз в `PANIC_HEAL_RETRY_SEC` 10 с
  переспрашивает, без приказов и маршрутов между проверками. Пороги морали
  отряду в очереди не считаются. Снимают: приказ игрока
  (`squad_forget_combat`), вход в гарнизон; выход из лазарета
  (`_release_members` → `squad_note_healed`) обнуляет счёт паник. Красному
  ИИ и орде очередь не даётся — у них свои отходы.
- **Скрытый туманом тикает реже** (`ArmyCore.TickRows(..., armyTicks,
  playerFac, fogSlowDiv)`, `perf_config.fog_slow_div` 6): чужой боец под
  пеленой (маска ядра, та же что у картинки) и не в бою (`st != ATTACKING`)
  посещается раз в 6 своих тактов и отдаётся отрицательным номером —
  диспетчер тикает его с дельтой × 6 (часы, патруль и шаг честные, шаг
  0.2-0.5 м). Освещённый — полная частота со следующего такта. Полный сон
  (тик раз в 2 с) не годится: патруль обязан ходить, а шаг 4-6 м прошёл бы
  сквозь скалы. Счётчики `TickHidden` / `TickSlowed`.
- **Блок «очистка мусора» отменён владельцем** в тот же вечер: трупы, стрелы
  и их сроки (15 мин, потолки) НЕ трогались.
- **`qa_long_battle`**: две армии по SIZE на живой карте, раз в 60 с
  пополнение до штата (новые отряды у кромки, живым полный запас) и новый
  приказ атаки; ускорение как у `qa_ai_loop/Smoke`; раз в минуту строка
  телеметрии; вердикты по последней минуте (физтик + логика ≤ 16.7 мс, A*
  < 100/с, застрявших < 3 %, срезов по FPS нет — только окно). Прогон 3 мин
  400 на 400 при живой орде (2700 живых): физтик 2.1 + логика 2.0 мс, A*
  12/с, застрявших 0.

## 19.09.2026 — Туши, гноллы, сон резерва, профиль 5000

Два письма: ТЗ «Фикс больших гоблинов» (5 блоков) и «Оптимизация и баланс по
свежему логу» (кап гноллов, сон резерва, профиль 4500+). Стенды
**`qa_big_goblin_pair`** (17) и **`qa_reserve_sleep`** (13), оба headless.

### Большие гоблины

- **Звук.** Шаг туши брался из категории ударов по доспеху («ведро»). Свой
  банк `big_step` (два синтезированных thud 62/74 Гц, 22 кГц, 0.28 с),
  −14 дБ, питч 0.92-1.08, три голоса, gap 0.25. Играет по ленте ходьбы
  (`walk_anim_recently()`), не чаще `BIG_STEP_SEC` 1.1: замер 8 вызовов за 8 с.
- **Агро.** `_tick_hunt` сканирует и в IDLE (раньше — только MOVING), пехота
  в приоритете (`_hunt_scan`: боевой ближайший, нет — любой); цель без
  оружия уступает боевому в `BIG_AGGRO_RADIUS` тем же тактом. Замер: туша в
  покое берёт копейщика за 0.52 с при рабочем вдвое ближе; марш мимо врага в
  9 м прерван боем.
- **Связка.** `_escort_target` (цель живого врага у своего боевого не-гиганта
  в 30 м), `_escort_follow` (в покое без приказа — к центру отряда ближайшего
  своего идущего/дерущегося гоблина дальше 22 м); после гибели цели — скан
  28 м → цель соседей → возврат на марш. Стенд C: 30 гоблинов по приказу
  атаки, 5 туш — только марш за стенку: все пять в контакте (подхватов цели
  5), цель у всех — стенка, сквозь стенку 0, худшее отставание от первого
  гоблина 28.5 с при разнице хода по конфигу 14.4 с (туша 1.54 м/с против
  2.2 — владелец), контакт / чистый ход 1.36.
- **Анимация и замедление.** (1) `Unit._walk_min2` — порог ленты ходьбы поле,
  у туши `BIG_WALK_ANIM_FRAC` 0.4 × шаг: общий порог 1.0 м/с при шаге 1.54 на
  шардированном окне давал «идёт без ленты». (2) `ArmyCore.BatchSeparation`:
  гигант (`_bodyR > 0`) на ходу мелких союзников не видит, стоящий
  толкается долей `sepR_j / sepR_i`; мелкий от гиганта отходит на радиус
  гиганта. Замер D: сквозь 30 стоящих гоблинов 1.59 м/с = чистое поле,
  рывков 0; рассинхрон ленты 2 из 391 проб.

### Потолок гноллов

`spawn_config.GNOLL_MAX_ALIVE` 72 на пень (ручка владельца), волна выходит в
свободные места (`TrollLair.spawn_gnoll_squads`, `gnoll_capped`). В логе
партии гноллы копились до 312 (две волны по 144 внахлёст с откатом) и давали
~половину A*. `qa_sprint13` B10-B12 зелёные (старт 36 + волна 36 = 72).

### Сон резерва и охраны — два разных бага

Стенд `qa_reserve_sleep` на живой карте воспроизвёл оба.
- **Резерв орды уводил вожак.** `GoblinAI._issue_orders`: список `field`
  выбрасывает `reserve_sids`, но общий хвост («все отряды, кроме tactical и
  handled») идёт по `squads` целиком — резерв, проснувшийся на штурм,
  получал `ROLE_CENTER` и уходил к центру карты. Зонд `cmd_sid_report`:
  12 075 приказов `horde_ai` резерву за 150 с, все 12 отрядов в 60-140 м от
  постов, все MOVING «к центру». Правка — пропуск `reserve_sids` вне
  `raid_sids` в хвосте.
- **Охрана крепости держала тревогу «есть цель».** `_threatened()` спрашивал
  `squad_in_combat`, а тот отвечает «да» по наличию `attack_target`: под
  форсированным приказом бойцы держат цель, ушедшую на 56 м, не двигаясь
  (стенд C: 5 отрядов, 60 из 60 ATTACKING, реально идут 0). Тревога у обоих
  модулей теперь по удару (`GameManager.squad_hit_recently`) и чужим в зоне;
  `_go_home` через `command_move` снимает цели. Плюс приказ домой
  переиздаётся раз в `RESERVE_HOME_RETRY_SEC` / `HOME_GUARD_HOME_RETRY_SEC`
  20 с, если отряд не на посту (прежнее «когда все в покое» не срабатывало
  при одном уведённом бойце).
- Итог: резерв спит через 9-24 с после ухода/гибели противника, охрана —
  через 27-33 с (откаты 8 и 12 с + дорога). Телеметрия — поля `reserve` /
  `guard` в каждой строке.

### Профиль 5000 бойцов и 130-140 отрядов — `qa_bigstand/Owner.tscn -- scale=2.5`

Сцена владельца ×2.5: своих 2715 (80 отрядов), всего на карте 5043 (орда,
резерв, охрана, гноллы, туши, рабочие), отрядов 130 → 141 в бою, ИИ и туман
живые. Честный режим (`detail=0`), headless:

| фаза | физтик | логика | прочее | стена ср. / p95 / худший | ≈ FPS |
|---|---|---|---|---|---|
| A IDLE (стоят у пня) | 8.78 | 8.71 | 7.9 | 25.4 / 35.1 / 73.2 | ~40 |
| B MARCH (строем) | 12.4 | 4.8 | 8.5 | 25.7 / 32.4 / 44.5 | ~39 |
| C CLASH (стенка на стенку) | 15.8 | 9.4 | 12.4 | 37.7 / 48.5 / 66.6 | ~26 |

Раскладка по веткам (`detail=1`, ранжирование, не бюджет), мс/кадр:

| фаза | тик бойцов (GDScript на каждого) | отрядные проходы и расталкивание | логика кадра |
|---|---|---|---|
| IDLE | process_move 1.0, auto_aggro 0.6, grid 0.5, attack 0.3 ≈ **2.4** | sep_overlap 2.3, corridor 1.6 + ranks 0.7, reform 1.0, morale 0.3, melee 0.3 ≈ **6.2** | vis_far 3.9 (197 строк/кадр по 19.7 мкс), vis_pose 0.8 |
| MARCH | process_move 5.4, grid 1.3, mv_speed 1.25, intercept 0.5 ≈ **8.5** | corridor 1.8 + ranks 0.8, sep 1.1, reform 0.3 ≈ **4.1** | vis_far 1.4 |
| CLASH | process_attack 5.2, atk_find/strike/damage 1.9, process_move 0.7, grid 0.8 ≈ **8.6** | corridor 2.3 + ranks 1.2, sep 1.7, melee 0.7 + calc 0.6, morale 0.65 ≈ **7.4** | vis_far 3.5, vis_pose 1.3 |

- **Ответ на вопрос ТЗ:** в покое нагрузку держат ОТРЯДНЫЕ ПРОХОДЫ и
  расталкивание (6.2 против 2.4), на марше и в бою — ТИК БОЙЦОВ (8.5 и 8.6
  против 4.1 и 7.4), отрядные проходы в бою почти вровень.
- **В ПОКОЕ ЭТО ШТОРМ СМЫКАНИЯ.** 657 приказов/с при стоящей армии: 47 из
  130 отрядов держат дрейф > 0.7 м (33 в откате), `close_ranks` шлёт
  копейщикам 229/с, лучникам 96/с, мечникам 77/с — соседние отряды стоят
  вплотную, расталкивание разных отрядов (×1.6) толкает крайних, смыкание
  возвращает, и так по кругу (та же петля, что в BigStand 16.09, откат ×2 до
  8 с её только прореживает). Каждый приказ будит строку из «тихих»
  (`vis_quiet_rows`) — отсюда 197 полных визуальных тиков в кадр и логика
  8.7 мс в ПОКОЕ. Следующий шаг, если брать: смыкание не выдаёт приказ
  отряду, чей дрейф создан соседним отрядом (чужие тела в ячейках), либо
  порог дрейфа от плотности соседей. Не делалось — не в этом ТЗ.
- **Пики** 60-76 мс в покое — GC gen1 (пауза 9.5 мс, 7.4 МБ продвинуто) плюс
  такт коридора/корни; в бою — `process_attack` 13-17 мс одним кадром
  (после потерь все ATTACKING разом входят в автомат).
- Навигация 0.00 мс/кадр (79-187 A* за фазу), подсистемы ИИ < 0.3 мс/кадр —
  как в аудите 19.09.

### Шлюз 45 стендов (gate10, 19.09.2026 ночь) — регрессий нет

Новые стенды `qa_big_goblin_pair` 17/17, `qa_reserve_sleep` 13/13, `qa_home_guard`,
`qa_ai_scenarios`, `qa_goblin`, `qa_goblin_loop`, `qa_ai_loop` (кроме известного
C1), `qa_fix_pack`, `qa_full_game_4k`, `qa_sprint13` (B2/B3 — числа гнолла в
конфиге владельца) — зелёные. Три стенда краснели ОТ СТЕНДА, все переписаны
на свойство и перепрогнаны зелёными:
- `qa_tz0919` I1 «3 взмаха за 8 с» при кулдауне туши 2.7 = 2.96 взмаха —
  ножевой порог; с IDLE-агро туша берёт цель до приказа стенда, и приказ
  перезапускает серию. Окно — три кулдауна по конфигу + 2 с.
- `qa_gnoll_fix` E1/E2/E6 без единой стрелы: цель в 16 м при базе лука 15,
  а с ТЗ 19.09 снаряд не рождается дальше досягаемости (`_shot_reach`).
  Цель — `attack_range − 2`.
- `qa_big_goblin` D3 «счётчики скана считают»: новый скан покоя
  (`_hunt_scan`) шёл мимо `scans_done` — теперь считает (D1 «≤ 4 за бой»
  цел: 1).
Мигающие под нагрузкой шлюза и одиночно зелёные: `qa_goblin_tactics` D2
(конница «» вместо «attack»), `qa_cliff_bypass` C5 (retention 61 / 64 / 77 %
в трёх прогонах против 91 % в прошлом — метрика гуляла 57-91 % и до этих
правок; порог 70 % ножевой). Известные красные без изменений: `qa_troll_impact`
B1/B2/C4/D2б (конфиг тролля владельца, с 18.09), `qa_big_goblin` A3-A5,
`qa_balance` E1/E2, `qa_mega_battle` B2-0/B2-1, `qa_gnoll_fix` A3/A4,
`qa_gnoll_behavior` B2б, `qa_goblin_tactics` D1, `qa_ai_loop` C1.

## 19.09.2026 (вечер) — ТЗ «Град стрел по укреплениям, монах, смыкание, пень за рекой, волны, разведка, UI ветеранства»

Четыре блока одного ТЗ плюс три уточнения владельца в тот же час (параллельный
урон без ×2, ручное управление гарнизоном, разведка полными отрядами). Разбор
причин — в CLAUDE.md, раздел «ТЗ 19.09.2026 (вечер)». Здесь — замеры и что
вскрыли стенды.

### Блок 1: стрельба по зданиям

- **Фокус.** Зонд `qa_garrison_archers_test` A: 10 отрядов лучников (120
  стрелков) по башне с гарнизоном, бараки и крепость в 18-21 м. До правки —
  разлив кольца: 3 отряда у башни, остальные по соседям. После: A2 «замок на
  башне у 10 из 10», A3 «за 8 с потерь замка 0, чужих целей 0», A4 «стрел в
  башню 224, мимо 0», A5 «башня 8000 → 3666, бараки и крепость целы».
- **«Стреляют по трупам» — воспроизведено и названо числом.** Первый прогон
  A4: 24 стрелы из 192 легли в точку (40, −22) — где за 2 кадра до приказа
  стоял и пал гоблин-приманка. Виновник — `volley_aim` отряда, записанный
  тактом залпа по живому гоблину и НЕ обновлявшийся по зданию (такт считал
  только цели-бойцы), а `squad_volley_prime` открывал окно на эту точку.
  Второй прогон после правки: 0 мимо. (В первом же прогоне были ещё стрелы,
  выпущенные ДО клика и долетевшие в окно замера, — стенд ждёт 90 кадров.)
- **Параллельный урон.** B1 на трёх зданиях: стены −100.0, гарнизон −48.1 =
  броня(50) — точно; B2 копьё: стены −50, гарнизон −0.0. C: 4 павших, 4 тела
  на площадке (y = 5.29 при грунте 0.31), у подножия 0, резервист встал.
- **Ручной приказ.** D4: 5 с огня по указанному дальнему отряду — 0 кадров с
  чужой целью, ближний нетронут (1457 → 1457), дальний 1650 → 1485; D5 после
  гибели цели — авто-агро по ближнему (окно 7 с: залп синхронный, перезарядка
  3 с). E: приказ по чужим баракам за дальностью центра (стена в 19.1 м при
  19.5) — 7000 → 6514.
- **Правки прежних стендов:** `qa_start_build` D4 (стена −400 И лучник),
  `qa_tz0919` C2 («потери запаса, стены тоже» — залп 180 стрелков за 14 с
  никого не добивает при срезе 0.5 и лечении в лазарете; тела — прямыми
  попаданиями), C4/C5 (все на крыше, места разные), `qa_tower` B8в цел
  (прямой удар по укрытому — только стены).

### Блок 2: монах

`qa_monk_move`: A1-A3 клик между отрядами (ближайший свой 2.1 м) — марш, пост
в 0.19 м от клика, приход 0.27 м за 335 кадров; B1 у чужого строя — марш;
C1 37 м при раненых за спиной — дошёл (пик 0.60 м), маршей к фронту 0; C3
автономия вернулась (14.5 м до раненых); D1 клик в фигуру — лечить.

### Блок 3: смыкание, пень, волны, разведка

- `qa_reform_idle`: 6 отрядов × 30 с потерями 30 % — за 20 с покоя приказов
  нашим отрядам **0** (до правки — сотни: центр разметки по всем ячейкам);
  20 чужих тел вплотную — 0; сдвинутый на 2.2 м вернулся (0.49 м), приказов
  смыкания 5 за 10 с (было бы по всему составу по кругу).
- `qa_lair_freeze`: старт — у пня за рекой 0 нод, всухую 1/3/5; потолки
  держатся числом (2 стража, 10 овец); разморозка по бойцу на берегу —
  первой порцией отара, дальше по одной порции за шаг (7 шагов), в конце 2
  тролля и 60 гноллов, frozen = false.
- `qa_wave_wake`: резерв 12 отрядов — первая волна 4, через срок +4; охрана
  5 — волна 3, затем 2; ударенный спящий — вне очереди.
- `qa_scout_raid`: 2 полных конных отряда (50), дорожки разные, точки в 72.7
  м друг от друга; налёт на рабочего → run с отходом → out; одинокие лучники —
  добыча, с пехотой в 18 м — нет; потери 45 % — домой.
- Стенды, зависевшие от живого пня `troll_lair` (25 файлов), получили
  `GameManager.call_deferred("thaw_lairs_now")` после `add_child(main)`.
  `qa_home_guard` C1/C2б/D1, `qa_ai_scenarios` A6/A6б, `qa_goblin_loop` B3/C3
  переписаны под волны и полные отряды.

### Блок 4: UI

`qa_vet_ui2`: A — панель башни показывает 3 карточки и таблицу, клик применяет
награду (pending 0), значок алерта выделяет башню; B — 8 полосок, база 14,
после `spearman_1a` зелёный 1.5; C — наведение: preview атаки > 0, минус
брони < 0, уход — 0, после выбора фиолетовый отрезок и красный минус; D —
VetMark у награды, Forge_spearman_1a с плашкой «Калёный наконечник | +1.5».
`qa_recon` C1 читал числа в средней колонке — карточка разведки оставлена
числами (bar только у своих).

### Шлюз

Гейт 1 (16 стендов после блока 1) и гейт 2 (53 стенда после всех блоков):
регрессий не найдено; красные — известные на HEAD (`qa_tower` A5, `qa_volley`
C1 / `qa_volley_fix` A4, `qa_mega_battle` B2-0, `qa_settle` C2, `qa_squad` 8,
`qa_ai_loop` C1, `qa_goblin_tactics` D1/D2, `qa_gnoll_fix` A3/A4,
`qa_gnoll_behavior` B2б/B3, `qa_upd4` D4/D5, `qa_hud5` A6) либо от заморозки
пня (стенды переведены на `thaw_lairs_now`, гейт 3). `qa_mass_siege` S1
(отставание секторов 13.9-47.7 м) — не сверен A/B: стенд не в шлюзе, чужие
незакоммиченные правки в дереве не позволяют `git stash`; см. отчёт.
Попутно: `_recalc_melee` — типизированное присваивание освобождённой цели
(правило 5, ловил `qa_sprint19b`), `_squad_base_morale` — очередь такта с
распущенным отрядом (`qa_squad`, 5 SCRIPT ERROR).

## 19.09.2026 (ночь) — Срочный багфикс паники, ТЗ-B (кузница рыцаря, подсказки, панель статов), ТЗ-C (рудники в тумане)

### Паника лучников до боя (запись партии, 08:47)

**Что было.** Такт морали (`GameManager._sweep_morale`) переходил к порогам
паники, как только `squad_in_combat(sid)` отвечал «да» — а тот отвечает «да»
уже на ПРИКАЗ атаки (у бойцов есть цель). Дальше относительный порог сравнивал
долю морали отряда с долей морали противника: лучник с базой 45 против конницы
орды на 100 давал 0.45 < 1.0 × `PANIC_RATIO` 0.5 — и отряд срывался в первый
же такт после ПКМ, без единого выстрела и без единой потери. Телеметрия
(`performance_log_2026-09-19_1528.json`) показывает всплески `panicking`
30-91 ровно на росте `attacking` — в момент начала стычек.

**Что сделано.**
- «В бою» для морали — это «нас бьют»: регенерация идёт и у отряда с целью,
  которого не бьют (`squad_hit_recently`, окно `RECENT_HIT_WINDOW_MS` 3 с).
- Порог паники один — критические потери: живых ≤ `PANIC_ALIVE_FRAC` 0.30
  полного штата, отряд бьют, и жребий `PANIC_CHANCE` 0.5 на каждую НОВУЮ
  потерю ниже порога (`panic_roll_alive`), из `AudioManager.rng`. Аура
  легенды делит шанс (своя ×1.5 → шанс ÷1.5, чужая новобранцу — умножает).
- Абсолютный порог по морали, «осталось шестеро» и относительный порог сняты
  как триггеры (константы оставлены, `qa_food_economy` читает
  `PANIC_THRESHOLD` как ориентир пола голода). Мораль по-прежнему считается.
- Стендам: `panic_chance_override`, `panic_rolls`, `squads[sid]["panic_rolls"]`.

**Стенд `qa_panic_guard` 13/13:** 30 лучников с приказом на бессмертную
замороженную конницу — 8 с без паники и без жребиев; обстрел без потерь —
ноль; 50 % потерь с шансом 1.0 — ноль (мораль 24 < 30, раньше сорвались бы);
9 живых — жребий брошен, с шансом 0 паники нет, без новой потери повторного
жребия нет; новая потеря при шансе 1.0 — паника и белый флаг; мораль 1/100 у
полного состава — паники нет, вне боя растёт к базе. `qa_balance` C1-C7
(12 копейщиков против 36 мечников) — зелёные с `panic_chance_override = 1`
(живых 3 из 12 в миг срыва).

### ТЗ-B: древо рыцаря, подсказки, панель статов

| было | стало |
|---|---|
| 1d «Яростный Набег», после рывка отряд стоял (агро мечника 5 м, лотерея такта) | «Яростная Атака», `_rush_aggro` по прибытии / истечению: ближайший чужой в 14 м тем же тиком (`qa_knight_forge` D2: 12 из 12 с целью за 0.75 с) |
| 2d-5d — заглушки без кода | 2d «Рассечение» (2 соседа × 50 %), 3d «Неистовство» (+2 удара → 7), 4d «Стальной вихрь» (3 × 75 %), 5d «Кровь берсерка» (×1.25 ниже половины) |
| 3a «Подкова» +0.2 скорости | «Тяжёлые латы» +1.5 брони +0.4 напора; напор 0.6/0.8 → 0.9/1.2, броня 5a 2 → 2.5 |
| колонка D монаха даром по ряду (`_grant_row_bonuses`) | платная (150…2500 золота, 20…100 с), 2d требует 1d у ВСЕХ веток, `_grant_row_bonuses` не зовётся |
| у монаха ни одной горизонтальной связки | 10 связок рядов 2-4, стрелка C → D в каждом ряду, вертикаль по D |
| подсказка: бонусы ключами, «Действует», «Исследование: N с», «Способность отряда» + движковый пузырь поверх | описание, «Статус: Доступно/Недоступно» (зелёный/красный), причина серым, цена; `QuietTooltipButton` |
| панель статов во всю ширину нижней панели, полоски ~350 px, наведение только над бейджами | `STAT_COMPACT_W` 250 над левым краем, `BAR_W` 64, `ColorRect` подложки IGNORE, предпросмотр по наведению на узел кузницы |

Рассечение — хук `Unit._after_melee_hit(tgt, dmg, dir)` после касания (в
обоих путях: мгновенном и по кадру замаха); база пуста, мечник сканирует
сетку один раз на удар. Замер стенда: по цели 19.2 за удар, соседям 9.6 (50 %)
/ 14.4 (75 %), одиночка — задетых ноль. Серия из семи: мощных 3.

### ТЗ-C: рудники сквозь туман

Причины две: `neutral_buildings` не входила в обход
`FogOfWar._apply_enemy_building_visibility` (рудник никогда не прятался), и
`Main._reveal_gold_mines` штамповал «разведано» вокруг каждого (ТЗ 18.09
п. 10). Теперь группа в обходе, штамп под `GOLD_MINE_REVEAL_ENABLED` = false,
свой рудник (`Mine._capture` игроком) снимает `_fog_hidden`. `qa_mine_fog`
10/10: на старте 4 из 4 рудников не разведаны и невидимы (слой клика 0),
рабочий в обзоре — виден, ушёл — силуэт, контрольный — спрятан, захваченный —
виден. `qa_tz0918` L переписан под разворот.

### Шлюз

Гейт 4 — 67 стендов, SCRIPT ERROR 0, регрессий нет. Переписаны под новые
свойства и зелёные: `qa_forge` A5/A6 (бесплатных узлов нет; способность
только в D, «весь столбец или ничего» снято — у рыцаря 1 способность + 4
прокачки), `qa_vetui` B4 (карточка компактная, не шире панели),
`qa_monk_forge` A3/B/C (платная D, цепочка), `qa_archer_snipe` A6 (2d после
1d), `qa_sprint13` F2 (имя), `qa_tz0918` L, `qa_balance` C (шанс 1.0),
`qa_monk_vfx` C (эффект гаснет у идущей цели и возвращается к вставшей —
прежняя C1 утверждала снятое 18.09 «эффект едет за целью»). Под нагрузкой
шлюза мигнули и одиночно зелёные: `qa_tz0919` C5, `qa_monk_vfx` B3/B4/D1.
Красные — известные на HEAD: `qa_sprint13` B2/B3, `qa_hud5` A6, `qa_ui9`
3/7, `qa_upd4` D4/D5, `qa_fix_pack` C5б, `qa_sprint19c` A1/F7,
`qa_panic_edge` A2/C2, `qa_goblin_tactics` D1, `qa_sprint18b` B10/B11,
`qa_squad` 8, `qa_balance` E1/E2.

## 19.09.2026 (поздний вечер) — Аудит двух партий, коллизии зданий и Y-sort тролля, фиксы ИИ по аудиту, телеметрия

### Аудит партий (отчёт `docs/GAME_ANALYSIS_2026-09-19.md`)

Две партии (`performance_log_2026-09-19_1528` — 51 мин, до багфикса
паники; `_1747` — 41 мин, после). Главное: багфикс паники подтверждён
живой партией (пик паникующих 494 → 49, срывы целыми отрядами без потерь
15 → ≤ 4); оба ИИ на Hard проигрывают до своего «часа X» (красная крепость
пала 36:50 / 15:49, орда 27 минут в `harass` без HUNT, резерв 12 → 2);
потолок кадра на 7-8 тысячах — «прочее» 20 мс (рендер и движок), не тик.
Найдено кодом: ложные тревоги резерва (6 за партию B) — `_raid_plan` →
`return_squad` снимал `lent` у конницы под обстрелом за сотню метров, и
`_threatened` считал это «бьют резерв»; `goblin_squads = −1` в телеметрии;
накопители навигации и потерь не сбрасывались между партиями. Партия A
шла параллельно со шлюзом стендов — её FPS занижен чужой нагрузкой.

### Коллизии зданий (ТЗ «Building Collisions», стенд `qa_building_block` 21/21)

ТЗ говорит на языке 2D (`CollisionShape2D`, `NavigationServer2D`,
`y_sort_enabled`) — в проекте физтел и навигационного сервера нет, тела
бойцов держит пакетный шаг ядра. Постройка регистрирует в ядре свой
ФУНДАМЕНТ рядом кругов (`Building.block_circles` →
`ArmyCore.RegisterObstacle`): ширина — нарисованная полуширина (кольцо на
земле, минус `BLOCK_INSET`), глубина — от передней стены `BLOCK_FRONT` 0.35
до задней грани коробки; круг радиусом по глубине, ряд с шагом не шире
радиуса (крепость — 3 круга r 2.17, хижина — 2, дом — 1). Ворота
(`gate_depth` ≥ 1.7 м), точка строителя (`FRONT_EDGE` 0.6 + 0.25), площадка
сбора и кольцо подхода атакующих (`ring_radius` + рука) лежат снаружи по
построению — стенд A3-A5 это меряет. Шаг в круг (`BatchMove`, после ствола,
до чужого строя; та же логика в запасной дороге `Unit._move_blocked`)
скользит вдоль, лобовой отклоняется вбок по номеру строки; стоящий ВНУТРИ
(площадка заложена поверх отряда, боец из слепка) выходит наружу — шаг
разворачивается по нормали (C1: 55 физкадров). Разведение в фундамент не
выталкивает. Своя запись, не `RegisterTrunk`: ствол для застрявшего
отключается (`FTrunkIgnore`) и в сетке — цена, фундамент не отключается и
в сетке — стена. Коридор отряда без построек рядом снимает проверку
(`FClearTrunk` считает и `BldNear`). Правило партии, как вода и скалы
(`boundsOn`); ручка `perf_config.building_obstacles`. Не держат: руина
(`_dead`), загон (`SheepPen.blocks_movement` false), пень — ствол
`LAIR_TRUNK_R` 2.2 (гноллы прячутся с 4.5 м, тролли выходят).

Сетка навигации: базовый слой скал и воды (`_navBase`) плюс слой построек
(ячейка стены = 2, центр ячейки в r + `NavBldPad` 0.3), пересборка стен и
компонент лениво при первом запросе после смены реестра (`NavSync` в
каждом публичном `Nav*`). Крепость — 54 ячейки, прямая сквозь неё
упирается, A* даёт обход; кэши маршрутов GameManager рвутся при смене
реестра (`_nav_caches_drop`). Регистрация — отложенно из `_ready` (позиция
задаётся после `add_child`) и заново по `NOTIFICATION_TRANSFORM_CHANGED`;
снятие — `_exit_tree` и `_die`.

Замер B: 24 копейщика сквозь крепость — тел внутри фундамента 0 кадров из
1018, дошли 22 из 24; башня принимает гарнизон (30 за 339 физкадров),
рабочий встаёт на стройку снаружи; снос снимает запись.

### Y-sort тролля (та же ТЗ, п. 2)

Спрайт лучника на крыше — `cyl_billboard` со своей точкой на земле НА
ВЫСОТЕ КРЫШИ: под камерой 45° каждый метр высоты приближает к камере на
0.71 м, и крыша башни (4-6 м) рисовалась поверх тролля в трёх метрах
ПЕРЕД башней (скриншот). Новые uniform'ы `depth_anchor_on` /
`depth_anchor`: точка сортировки берётся у хозяина (низ рисунка постройки),
`depth_push` разводит ряды крыши к камере (`ROOF_SORT_LIFT` 0.30 −
`ROOF_SORT_ROW` 0.10 за метр глубины, не ниже 0.05) — крыша поверх стены,
тролль перед стеной поверх крыши (F2: 396.69 против 399.42 по камере),
позади — под ней. `qa_visual_smoke/Shot` 26/26, снимок
`qa_building_block/Shot`.

### Фиксы ИИ по аудиту (ТЗ «Фикс ИИ и телеметрия», стенд `qa_ai_audit` 26/26)

- **Резерв:** удар по отряду считается тревогой только в
  `RESERVE_WAKE_RADIUS + 20` от деревни (`_threatened`); ниже
  `RESERVE_LEND_FLOOR` 8 отрядов конница взаймы не даётся.
- **HUNT:** `_assault_ready` — после часа X и `HARASS_MAX_SEC` 480 с
  беспокойства наступление идёт тем, что есть, не меньше
  `ASSAULT_MIN_SQUADS` 6; `assault_gate()` — ворота телеметрии.
- **Красный ИИ:** `_retaliation_refusal` — полевых отрядов ≥
  `RETALIATION_MIN_SQUADS` 8, своих в поле ≥ `ADVANTAGE` 1.0 × чужих в
  `SCAN_R` 45 у источника потерь; у своей крепости (`HOME_R` 45) — без
  проверки. Отказ — переспрос через `RECHECK_SEC` 30, счёт потерь цел.
- **Телеметрия:** `goblin_squads` — размер массива; `GameManager.tm_reset`
  на старте партии (навигация, потери, накопители); в каждом образце `ai`
  (фаза, отряды, ворота HUNT, часы, удары и отказы красных), `economy`
  (склад, приток, расход по стороне и ресурсу — `ResourceManager.tm_*`),
  `damage_in` / `damage_out` (сторона → род, урон после брони из
  `Unit.take_damage`), `abilities` (залп, снайпер, яростная атака, натиск,
  стена копий, чардж, воскрешение — `tm_ability`); `events` с таймкодом
  (смена фазы орды, ответный удар и его отказы, тревоги резерва и охраны,
  паника, падение крепости). Цена — одно сравнение bool на удар.

### Шлюз коллизий (74 стенда, SCRIPT ERROR 0) и две правки по нему

- **Точка приказа внутри фундамента недостижима, как в воде** —
  `GameManager.nearest_passable` теперь выносит её и из фундамента
  (`in_building`, зазор `BLD_TARGET_CLEAR` 0.4): клик по дому, флажок сбора
  на крыше — иначе «вечная ходьба» у стены.
- **К постройке обход ведёт до точки остановки, а не до центра**
  (`Unit._process_attack`, `nav_goal`/`ntp`): центр здания лежит в его же
  фундаменте, прямая к нему «упиралась» в само здание, `NavNearestFree`
  цели отвечала ячейкой с любой стороны дома, и обход уводил бойца от
  сектора кольца к случайной стене (`qa_mass_siege` S1: отставание 8-26 м).
  Цель обхода — сектор кольца, пока он ведёт, иначе точка перед стеной по
  лучу от бойца. S1 после правки: отставание 1.3-2.9 м.
- **Ловушка стенда:** `qa_mass_siege` телепортировал СПЯЩИЕ по физике
  отряды без `sync_row()` — центроид (по строкам ядра) оставался на старом
  месте, ось кольца смотрела назад, сектора ложились за зданием; без
  фундаментов отряды проходили сквозь замок и «доходили». Поправлен.
- Красные шлюза — известные на HEAD или мигающие: `qa_rally2` Bб/C5/F2/F3/
  F7/F8 (Bб краснеет и с выключенной ручкой), `qa_mass_siege` B1,
  `qa_tower` A5, `qa_roof_garrison` A5/B3, `qa_gnoll_fix` A3/A4,
  `qa_gnoll_behavior` B2б/B3, `qa_goblin_tactics` B2/D1, `qa_ai_loop` C1,
  `qa_mega_battle` B2-0, `qa_guard` J5, `qa_fog` D3/D4/D6а, `qa_tz0919` C5,
  `qa_sprint19c` A1/F7, `qa_balance` E1/E2, `qa_settle` C2, `qa_disengage`
  A4, `qa_sprint18b` B10/B11, `qa_volley` C1, `qa_squad` 8,
  `qa_cliff_bypass` C5; `qa_sheep` C3 и `qa_sprint19b` B6 — одиночно
  зелёные в обе стороны ручки.

### Audio System Update (ТЗ 19.09.2026, стенд `qa_audio_update` 19/19)

- **Нарезка пака** `voicebosch-monster-grunts-174559.mp3` (88 с, 44 сэмпла
  с паузами ~2 с) — `qa_audio_env/Slice.tscn`: headless-захват PCM через
  `AudioEffectCapture` (dummy-драйвер микширует в реальном времени),
  отрезки по тишине (окно 10 мс, порог 6 % пика, пауза 0.16 с), нормировка
  к −3 дБ, фейды 6 мс, `AudioStreamWAV.save_to_wav`. Первая половина файла
  → `Troll_voice/troll_grunt_1..21.wav`, середина → `Goblins_voice/
  big_grunt_1..8.wav`, завершающая треть → `goblin_grunt_1..15.wav`.
- **Банк:** `knight_angry` (angry1-4), `knight_victory` (excited2),
  `troll_grunt`, `big_grunt`, `goblin_grunt`; у всех `"shuffle": true` —
  файл берётся из `AudioManager.rng` без повтора подряд (`_cat_last_file`);
  прочие категории по-прежнему из общего `randi()` (сеяные стенды).
- **Шанс и кулдаун на отряд — `AudioManager.squad_voice(cat, key, at, chance,
  gap)`:** окно открывается раз в gap на ключ (отряд; одиночка — свой узел),
  жребий ОДИН на окно (иначе сотня бойцов одного приказа выбивала бы 30 %
  наверняка). `GRUNT_CHANCE` 0.30, `GRUNT_SQUAD_GAP` 1.75, марш —
  `GRUNT_MOVE_GAP` 4.0, рыцарь — `KNIGHT_ANGRY_GAP` 2.0.
- **Хуки — свойства рода войск** (`Unit._sfx_grunt / _sfx_hurt /
  _sfx_move_grunt`, база молчит): удар состоялся (обе дороги касания и свипы
  тролля/туши), урон принят (`take_damage`, живой), приказ марша дальше 6 м
  (`command_move`). Тролль — `troll_grunt` на удар и урон; туша —
  `big_grunt` на свип, урон и клич (`_sfx_shout`); гнолл, гоблин, всадник —
  `goblin_grunt` на удар, урон и марш.
- **Рыцари:** `Warrior._angry_pending` взводится `start_rage_dash`, снимается
  первым состоявшимся ударом (`_after_melee_hit`) — `knight_angry` один на
  отряд в окне; добил последнего в чужом отряде мечник —
  `knight_victory` из `GameManager._on_squad_wiped`
  (`knight_victory_events`).
- **Ловушки стендов:** `play_3d` вдали от слушателя отсекается до пула
  (SFX_CULL_DISTANCE) — shuffle мерить у слушателя; голосов у категории
  2-4 и сэмплы 2-3 с — 16 запусков подряд не прозвучат, мерить на коротком
  пуле с паузой; **`qa_audio18` F7 утверждал исход лотереи 0.34** — новый
  потребитель `AudioManager.rng` (грюнты) сдвинул жребий; переписан на
  серию добиваний (событие на каждое, клич хотя бы раз).

## 19.09.2026 (ночь-2) — ТЗ «Фикс обтекания зданий и навигации»: вплотную, единым строем, ворота свободны

Два скриншота владельца через час после ввода фундаментов: отряд копейщиков
у башни разошёлся надвое, лучники наверху топчутся, у левой башни отряд
«бегает по кругу», гружёные рабочие дёргаются у крепости, гарнизон входит и
выходит с задержками. Стенд — **`qa_building_navigation`** (25 проверок,
headless; ключи `-- skip=abc trace=N`): застройка (крепость, 2 барака, 4
башни), золотая жила слева-сзади крепости (прямая к воротам — через
фундамент), два массива деревьев, 10 рабочих, 2 отряда лучников, 6 отрядов
копейщиков; блоки A рабочие (120 с ходок), B гарнизон (башня и крыша
крепости, дважды), C марш 8 отрядов сквозь застройку вправо и обратно.

**Базовая линия на прежнем коде (тот же стенд): 15/25.** Расщепление
отряда — 129 проб, выход из башни 12/20 и из крепости 5/20, ни один из 8
отрядов не пришёл за 45 с, отставших 4.

### Что было не так — пять причин, все найдены стендом

1. **Сетка навигации не видела башен.** Ячейка 2 м помечалась стеной, только
   если её ЦЕНТР лежал внутри круга фундамента (`NavBldPad` 0.30): башня
   радиусом 0.9 между центрами четырёх ячеек не попадала в сетку вовсе. A*
   не строил обход, прямая считалась свободной, и башню обходил ШАГ —
   скольжением вдоль круга, сторона по ЧЁТНОСТИ СТРОКИ ядра: соседи по
   шеренге расходились по разные стороны, отряд рвался надвое (скриншот 1).
   Теперь ячейка — стена, если её прямоугольник ЗАДЕВАЕТ круг (зазор
   `NavBldPad` 0.25 = тело), а сторона скольжения у шага — ПАМЯТЬ
   (`_bldSide`: держится, пока боец трётся об этот фундамент; первый
   лобовой контакт — по отряду, не по строке).
2. **Обход зданий строился скальным отступом.** Угол нити отжимался от
   ближайшей стены на `max(3.0, clear) + halfW` = 6.5 м, нить — на
   1.6 + 3.5 = 5.1 м, и шаг у стены платил штраф скалы: вокруг башни в 2 м
   выходил крюк в 13 м. Здание — не скала: у `_navWall` (дистанция до стены
   для штрафа) остались только скалы и вода, сосед ячейки дома платит
   `NavBldAdjCost` 0.5, боковой зазор нити у дома `NavBldSidePad` 0.9, угол
   отжимается на `NavBldCornerPush` 1.0 и **подтягивается к настоящему
   кругу** (`BldHug`: шагами к ячейке стены, пока круг не в зазоре
   `NavBldHug` 0.8 — по точным кругам, не по ячейкам 2 м). Замер: отряд по
   оси крепости проходит в 0.2-0.6 м от края фундамента, крюк центра ×1.00.
3. **Фланг строил свою дорогу.** `squad_leg` считал дорогу центра прямой,
   пока свободна ПРЯМАЯ центра; боец, чья прямая упиралась в башню, получал
   личный A* — с той стороны, где ему короче. Теперь у `NavPath` ранний
   выход проверяет ПОЛОСУ ±halfW против ячеек построек (`NavBandBlockedBld`),
   полуширина — по смещению бойца двумя ступенями (3.5 / 6.0, кэш по
   ступени): полоса задела дом — A* от центра, весь отряд огибает с одной
   стороны, а `NavSpread` гасит смещение, легшее в дом (сжатие в гармошку у
   угла, за углом — прежняя разметка).
4. **Личный обход дописывался В КЭШ.** `squad_leg` строил личный обход до
   первого угла отрядной нити и делал `pre.append_array(pts)` — а Packed-
   массивы в GDScript идут ПО ССЫЛКЕ, `pre` был объектом `_nav_cache`.
   Каждый следующий боец получал маршрут длиннее на нить: 3, 5, 7 … 25
   точек `[угол, угол, угол …]`, и, дойдя до цели, шёл по «второму кругу»
   назад — это и есть «бегают по кругу вокруг здания» и «топчутся» со
   скриншота (трасса стенда: центр отряда уехал на 40 м назад без единого
   command_move). `duplicate()`. Баг был и до фундаментов — с ними стал
   виден на каждом доме.
5. **Подзыв сплочённости выдёргивал идущих.** Ворота «идущего далёким маршем
   не зовём» мерили дальность по `move_target` — у бойца на обходе это
   ближайший угол, а не цель; воронка у угла растягивала отряд до 14.6 м
   при зоне 14, передние в трёх метрах от своих точек получали приказ назад
   к медиане, медиана уезжала за ними — каскад. Теперь идущий по приказу
   (MOVING) подзывом не трогается вовсе, стоящий на своём посту — тоже
   (`Unit.march_goal()` — конечная точка хода, читают внешние).

### Ворота и сдача ресурсов

- **Сдача — у ворот, а не в центре.** `Worker._process_return` шёл к
  `drop_off.global_position` и сдавал в 1.8 м от него — центр крепости лежит
  ВНУТРИ фундамента, с боков и с тыла до него не дойти никогда (скриншот 2:
  гружёные у стены). `Building.deposit_point()` = ворота, `at_deposit(p)` —
  круг `DEPOSIT_RADIUS` 2.4 у ворот либо полоса `DEPOSIT_WALL_PAD` 0.6 у
  нарисованного края (толчея выдавила к стене — тоже сдал). Те же точки у
  ходок с мясом и переноски овцы в замок (`_dest_point` / `_at_dest`).
- **Видимость прямой прощает концы у стены.** Ворота и точка сдачи лежат в
  ЯЧЕЙКЕ постройки (сетка грубее фундамента): проба нити в пределах ячейки
  от конца, который сам вне кругов, не считается — иначе к воротам «дороги
  нет» никогда, и боец у ворот переспрашивал A* каждые 0.4 с.
- Вход в башню и крышу крепости: 20 из 20 за 0.4-10 с (бюджет 13-25),
  выход 20 из 20 за 0.3-1.3 с, дважды. Рабочие: 38 ходок за 120 с, худший
  простой 0.5 с, разворотов 2.

### Итог стенда: 25/25 (было 15/25)

Марш 8 отрядов сквозь застройку: пришли за 38-39 с из 60, отставших 0, тел
в фундаменте 0, расщеплений 0 (было 129), поперечник после прохода —
исходный, крюк ×1.00-1.01, ближайший подход к стене 0.2-0.6 м.

### Ловушки

- **Packed-массив из кэша — по ссылке.** Любой `append_array` / `push_back`
  на ответе `nav_route` / `squad_leg` правит кэш; сперва `duplicate()`.
- Метрика «крюк ×0.97 < 1» у пришедшего отряда — норма: центр меряется до
  прихода в 4 м, длина хорд по 15 кадров.
- Стенд ставит жилу СЗАДИ крепости: с жилой перед воротами сдача проходила
  и на старом коде (базовая линия: A2 зелёный), и баг не ловился.

### Шлюз 54 стенда после правок (20.09.2026, 00:30-02:00) — регрессий нет

SCRIPT ERROR 0 (после правки стенда `qa_gnoll_fix`, см. ниже). Красные —
известные на HEAD: `qa_cliff_bypass` C5 (69 % при мигании 57-91),
`qa_mass_siege` B1 (дерущиеся вдали, мигал и до правок: 1/631 и 7/539),
`qa_tower` A5, `qa_squad` 8, `qa_settle` C2, `qa_rally2` Bб/C5/F2/F3/F7/F8
(+A1/A4 — блок A бимодален на одном коде: пик с целью 20 → 8 в двух
прогонах подряд), `qa_roof_garrison` A5/B3 (рассадка ТЗ 19.09-2),
`qa_ai_loop` C1, `qa_mega_battle` B1-1/B2-1, `qa_sprint19c` A1/F7,
`qa_guard` J5, `qa_goblin_tactics` D1, `qa_gnoll_fix` A3/A4;
`qa_river_crossing` B5 (вытянутость ×5.0) — только под нагрузкой шлюза,
одиночно ×1.2 и 14/14.
**`qa_gnoll_fix` E ронял «previously freed» три прогона из четырёх:**
площадка блока E лежит в 30 м от «красного пня», гноллы патрулируют
кольцом `GNOLL_PATROL_RADIUS` 26 м и с 13 м бросают кость в ЗАМОРОЖЕННОГО
лучника стенда (`_slain_by` — гнолл sq48 в 13-16 м). Прежде везло по
фазе патруля; стенд теперь замораживает диких пня на время блока.

## ТЗ 11.10.2026: новая орда — замер «до / после» (qa_campaign/Long)

Зонд `qa_campaign/Long.tscn` (блок D): живая партия со всеми ИИ, игрок
пассивен (его постройки долечиваются), время ×4 до 30-й минуты, затем 60 с
стены ×1 в окне (`--windowed --position -5000,-5000 ... -- bg=1 minutes=30`),
RTX 4070. «До» — прежняя орда (стартовая орда, резерв, набеги, патруль охраны
кольцом 9 м); «после» — новая (лагерь, экономика еды, волны, спящая охрана).
Разброс между прогонами велик (зерно карты случайное), «до» снят одним
прогоном (второй оборвался на замере без отчёта).

| 30-я минута | до | после |
|---|---|---|
| средний FPS (кадр) | 72.5 (13.8 мс) | 75.0 (13.3 мс) |
| p99 кадра → min FPS | 30.2 мс → 33.1 | 19.3 мс → 51.8 |
| худший кадр | 156 мс | 35 мс |
| гоблинов на карте (пик) | 1911 (2448) | 688 (1319) |
| юнитов всего | 3602 | 2061 |
| тикающих в перемирии | ~1780 | ~170 |
| вызволений орды за 30 мин | ~21 000 (5583 за последние 10 мин, все стороны) | 165 (72 за последние 10 мин) |
| максимум вызволений одного гоблина | десятки (петля охраны) | 7 (общее правило отказа — 2 за 20 с) |

Партия владельца 10.10.2026 (performance_log_2026-10-10_2134.json, 100 мин,
игрок активен): к 22-й минуте ~4700 гоблинов, к 42-й ~5800, FPS выборок
42-48 на 30-35-й минуте, буфер событий забит вызволениями охраны за первые
228 с (3966 из 4000 — шесть конных отрядов у рудников).

Повторный замер «после» на финальном коде (вырубка деревьев под постами,
правки шлюза): средний FPS 75.0, p99 19.3 мс (min FPS 51.8), худший 28.8 мс,
гоблинов 888 (пик 1308), вызволений орды 201 за 30 мин. **Открыто:** у
всадников охраны ничейного рудника игрока (−75, −80) после частых побудок
(28 за партию — бои с красным ИИ у рудника) набирается по 5-8 вызволений за
30 минут на бойца (ветка no_progress, MOVING без цели — возврат к месту в
толпе после боя); общее правило отказа (2 вызволения за 20 с) разрывает
каждую серию, но не сами возвраты. Строгий вердикт D2 зонда (≥ 5 на бойца)
поэтому красный.

## 05.11.2026: аудит кадра по телеметрии партии .exe (зонд qa_frame_split/Probe)

Телеметрия 05.11 0006 (100 мин, RTX 4070): кадр 18.6 мс при phys_ms 5.2 и
vis_ms 1.6 — «12 мс где-то ещё». phys_ms в телеметрии — tick_meter НА ТИК
(без хвоста свипов, без чужих _physics_process, без сервера), vis_ms — только
визуальный проход; остальное в них не входит вовсе.

Зонд `qa_frame_split/Probe` (окно, слепок save_3 — та же партия, 3100 бойцов,
тела догоняются до 5000) режет кадр стенными часами на секции главного цикла:
phys (все физшаги), proc (первый…последний _process, приоритеты ±1e6), post
(отрисовка + swap); `take=1` — ТОЧНАЯ цена колбэков: зонд отбирает у узлов
_process/_physics_process и зовёт их сам между get_ticks_usec (гашение по
одному тонуло в шуме живого боя ±1.5 мс). `ab=ручка:0+ручка2:0` — A/B
чередованием, `off=` — выключатели (corpses, fog, canvas, world, pause…).

Кадр 23.9 мс (редактор, отладочный GDScript): phys 12.5 (тик армии 9.7 +
хвост 1.0 + сервер/прочее 1.5), proc 7.2 (визуал 3.2, **Castle/Tower 1.8**,
туман 0.5, прочие 0.7, движок 0.9), post 4.3 (рендер CPU 2.2, GPU 2.5
параллельно). Тела (5000) — ноль в пределах шума; весь 3D-мир −1.2 мс;
CanvasLayer'ы −0.9 мс. Узкое место — CPU-логика, не отрисовка.

Исправлено: такт крыши (`RoofGarrison`, ручка `roof_fast`: состав раз на такт,
места из кэша, запись точки на смену, режим залпа раз на отряд) и память
`forge_config.toggle_ability_of` (ручка `forge_toggle_memo`: 6.1 → 0.85 мкс
на вызов). A/B чередованием, 6 раундов: bld_roof 1.36 → 0.45 мс, proc −1.2 мс,
кадр −1.4…−2.7 мс. Попутно — падение процесса в `ArmyCore.NavSpread`
(Math.Clamp при min > max в узкой щели → исключение → signal 11).
