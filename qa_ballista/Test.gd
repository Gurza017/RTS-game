extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_ballista — БАЛЛИСТА НА БАШНЕ (ТЗ 05.11.2026, второе письмо, п. 8)
## ═══════════════════════════════════════════════════════════════════════════
##   A УСТАНОВКА — цена списана, таймер башни, ballista_installed
##   B ВЗАИМОИСКЛЮЧЕНИЕ — с гарнизоном не ставится; с баллистой гарнизон не
##     принимается, ПКМ-посадка отбита подсказкой
##   C БЛИЗКО (12 м) — попаданий ≥ 80 % (сеяно); линия 10 клеток: погибшие
##     только в полосе ±0.7 м, 9-11 тел, лишних нет
##   D ДАЛЕКО (30 м) — попаданий 35-65 %
##   E ТРОЛЛЬ — жив после 2-го попадания, гибнет на 3-м (настоящий полёт)
##   F СВИНОВСАДНИК — с одного попадания
##   G УЛУЧШЕНИЯ — перезарядка ×0.80/×0.65/×0.50 от базы, предел заперт
##   H ТУМБЛЕР ВЫКЛЮЧЕН — не стреляет и не рисуется
##   I СОХРАНЕНИЕ — ступень и наличие доезжают через слепок
##   J ДАЛЬНОСТЬ — за BALLISTA_RANGE (+1 м) не стреляет, внутри (−1 м) — да
## Числа — из конфига (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_ballista/Test.tscn

const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Tower := preload("res://scripts/Tower.gd")
const _GS := preload("res://scripts/game_settings.gd")
const _Save := preload("res://scripts/SaveLoadManager.gd")
const F := Constants.FACTION_PLAYER
const GF := Constants.FACTION_GOBLIN

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _bal_saved: bool = true

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(400.0, true, false, true).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
		verdict("Z0 стенд дошёл до конца", false)
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	_GS._ballistae = _bal_saved
	print("\n═════ ИТОГ qa_ballista: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _gh(x: float, z: float) -> float:
	return GameManager.get_terrain_height(x, z)

func _spawn(kind: String, fac: int, at: Vector3, freeze: bool = true) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, _gh(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	if freeze:
		u.set_tick(false)
	return u

func _squad(kind: String, fac: int, pts: Array, freeze: bool = true) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for p in pts:
		var u := _spawn(kind, fac, p, freeze)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

## Убрать всех живых в радиусе — СМЕРТЬЮ (строка ядра, сетка, отряд)
func _wipe(at: Vector3, r: float) -> void:
	for u in get_tree().get_nodes_in_group("all_units"):
		if not is_instance_valid(u) or not (u is Unit):
			continue
		var un := u as Unit
		if un.is_dead() or un.garrisoned:
			continue
		var p: Vector3 = un.global_position
		if Vector2(p.x - at.x, p.z - at.z).length() < r:
			un.take_frac_damage(10.0)
	await pframes(3)

func _kill_all(men: Array) -> void:
	for m in men:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).take_frac_damage(10.0)

func _tower_at(at: Vector3) -> Castle:
	var tw: Castle = _Tower.new()
	tw.faction = F
	main.world_add(tw)
	tw.global_position = Vector3(at.x, _gh(at.x, at.z), at.z)
	await pframes(4)
	return tw

func _rich() -> void:
	for r in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
		ResourceManager.set_amount(F, r, 50000.0)

func _run() -> void:
	_GS.load_view_settings()
	_bal_saved = _GS._ballistae
	_GS._ballistae = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(20)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander",
			"lair_director", "pig_boss_cmd", "autosave"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			(nd as Node).set_process(false)
			(nd as Node).set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_rich()
	await _a_install()
	await _b_exclusive()
	await _c_near()
	await _d_far()
	await _e_troll()
	await _f_rider()
	await _g_upgrades()
	await _h_toggle()
	await _i_save()
	await _j_range()
	_finish()

# ─────────────────────────────────────────────────────────────────────────────
const ARENA := Vector3(-40.0, 0.0, -20.0)

func _a_install() -> void:
	print("\n═════ A. УСТАНОВКА ═════")
	main._clear_trees(ARENA, 45.0)
	await _wipe(ARENA, 50.0)
	var tw := await _tower_at(ARENA)
	var cost: Dictionary = tw.call("ballista_install_cost")
	var before: Dictionary = {}
	for k in cost:
		before[k] = ResourceManager.get_amount(F, int(k))
	verdict("A0 установка доступна на пустой башне", bool(tw.call("ballista_can_install")))
	verdict("A1 заказ принят", bool(tw.call("ballista_start")))
	var spent := true
	for k in cost:
		if absf(before[k] - ResourceManager.get_amount(F, int(k)) - float(cost[k])) > 0.5:
			spent = false
	verdict("A2 цена списана ровно (%s)" % str(cost), spent and not cost.is_empty())
	verdict("A3 идут работы, баллисты ещё нет", bool(tw.call("ballista_busy"))
		and not bool(tw.call("ballista_installed")))
	verdict("A4 повторный заказ во время работ отклонён", not bool(tw.call("ballista_start")))
	var need: int = int(_UCfg.BALLISTA_BUILD_SEC * 60.0) + 120
	var t := 0
	var t0: float = Unit.game_sec
	while not bool(tw.call("ballista_installed")) and t < need + 600:
		await pframes(10)
		t += 10
	var took: float = Unit.game_sec - t0
	verdict("A5 баллиста встала по таймеру башни", bool(tw.call("ballista_installed")),
		"%.1f с игры при сроке %.0f" % [took, _UCfg.BALLISTA_BUILD_SEC])
	verdict("A6 срок работ не короче заказанного", took >= _UCfg.BALLISTA_BUILD_SEC - 0.3)
	await frames(4)
	var mod = tw.call("ballista_module")
	var spr = mod.sprite() if mod != null else null
	verdict("A7 рисунок баллисты на площадке", spr != null and is_instance_valid(spr)
		and (spr as Node3D).visible and (spr as Node3D).position.y > 1.0,
		"y=%.2f" % ((spr as Node3D).position.y if spr != null else -1.0))
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)

func _b_exclusive() -> void:
	print("\n═════ B. ВЗАИМОИСКЛЮЧЕНИЕ С ГАРНИЗОНОМ ═════")
	var at := ARENA + Vector3(0, 0, 0)
	await _wipe(at, 50.0)
	var tw := await _tower_at(at)
	var ar := _squad("archer", F, [at + Vector3(4, 0, 4), at + Vector3(5, 0, 4), at + Vector3(4, 0, 5)], false)
	verdict("B1 лучники садятся в пустую башню", tw.garrison_now(int(ar[0])))
	verdict("B2 с гарнизоном баллиста недоступна", not bool(tw.call("ballista_can_install"))
		and not bool(tw.call("ballista_start")), "причина «%s»" % String(tw.call("ballista_refusal")))
	tw.call("release_all")
	await pframes(4)
	verdict("B3 гарнизон вышел — установка снова доступна", bool(tw.call("ballista_can_install")))
	tw.call("ballista_apply", true, 0)
	verdict("B4 с баллистой башня лучников не принимает", not tw.garrison_accepts("archer")
		and not tw.request_garrison(int(ar[0])))
	var sm = main.selection_manager
	sm.selected_units.clear()
	for m in ar[1]:
		if is_instance_valid(m):
			sm.selected_units.append(m)
	sm._sel_rebuild()
	var r0: int = int(sm.ballista_refusals)
	var eaten: bool = sm._try_garrison(tw)
	var note = main.hud.get_node_or_null("Notice")
	var txt: String = String(note.text) if note != null else ""
	verdict("B5 ПКМ-посадка отбита подсказкой", eaten and int(sm.ballista_refusals) == r0 + 1
		and txt.to_lower().find("баллист") >= 0 and tw.garrison.is_empty(), "«%s»" % txt)
	sm.selected_units.clear()
	sm._sel_rebuild()
	_kill_all(ar[1])
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)

## Ряды гоблинов вдоль направления выстрела: столбец по центру лежит на линии
func _grid_along(tp: Vector3, dir: Vector3, d0: float, rows: int, cols: int) -> Array:
	var side := Vector3(-dir.z, 0.0, dir.x)
	var pts: Array = []
	for r in range(rows):
		for c in range(cols):
			var p: Vector3 = tp + dir * (d0 + float(r)) + side * (float(c) - float(cols - 1) * 0.5)
			pts.append(p)
	return pts

func _accuracy(tw: Castle, dist: float, n: int, seed: int) -> float:
	var mod = tw.call("ballista_module")
	mod.seed_rng(seed)
	var dir := Vector3(1, 0, 0)
	var tp: Vector3 = tw.global_position
	var foe := _spawn("goblin_spearman", GF, tp + dir * dist)
	await pframes(2)
	var h0: int = int(mod.hits)
	for i in range(n):
		mod.fire_at(foe, 1.0, -1, true, true)
	var h: int = int(mod.hits) - h0
	foe.take_frac_damage(10.0)
	await pframes(2)
	return float(h) / float(n)

func _c_near() -> void:
	print("\n═════ C. БЛИЗКО: ТОЧНОСТЬ И ЛИНИЯ ═════")
	await _wipe(ARENA, 55.0)
	var tw := await _tower_at(ARENA)
	tw.call("ballista_apply", true, 0)
	await pframes(2)
	var acc: float = await _accuracy(tw, 12.0, 20, 1105)
	verdict("C1 на 12 м попаданий ≥ 80 %% из 20 (ожидание %.0f %%)" % (_UCfg.ballista_accuracy(12.0) * 100.0),
		acc >= 0.80, "%.0f %%" % (acc * 100.0))
	# Линия: 60 гоблинов сеткой 5×12, ряд за рядом по ходу выстрела
	var dir := Vector3(1, 0, 0)
	var tp: Vector3 = tw.global_position
	var sq := _squad("goblin_spearman", GF, _grid_along(tp, dir, 6.0, 12, 5))
	await pframes(3)
	var men: Array = sq[1]
	# Цель — центральный столбец, 7-й ряд (12 м от башни)
	var tgt: Unit = men[6 * 5 + 2]
	var mod = tw.call("ballista_module")
	# Позиции — ДО выстрела: павший узел освобождается, читать его потом нечего
	var pos0: Array = []
	for m in men:
		pos0.append((m as Unit).global_position if is_instance_valid(m) else Vector3.INF)
	mod.fire_at(tgt, 1.0, 1, true, false)
	await pframes(2)
	var dead := 0
	var off_line := 0
	var imp: Vector3 = mod.last_impact
	var ld: Vector3 = mod.last_dir
	var f0: float = -(float(_UCfg.BALLISTA_CELLS_BACK) + 0.5) * _UCfg.BALLISTA_CELL_M - 0.05
	var f1: float = (float(_UCfg.BALLISTA_CELLS_FWD) + 0.5) * _UCfg.BALLISTA_CELL_M + 0.05
	var survived_in := 0
	var in_band := 0
	for i in range(men.size()):
		var q: Vector3 = pos0[i]
		if not q.is_finite():
			continue
		var m = men[i]
		var is_dead: bool = not is_instance_valid(m) or (m as Unit).is_dead()
		var rx: float = q.x - imp.x
		var rz: float = q.z - imp.z
		var t: float = rx * ld.x + rz * ld.z
		var perp: float = absf(rx * ld.z - rz * ld.x)
		var on: bool = perp <= 0.7 and t >= f0 and t <= f1
		if on:
			in_band += 1
		if is_dead:
			dead += 1
			if not on:
				off_line += 1
		elif on and perp <= _UCfg.BALLISTA_LINE_HALF_W:
			survived_in += 1         # стоял в полосе и выжил
	# РАЗВОРОТ (ТЗ 11.11.2026, четвёртое письмо): по пехоте болт ограничен —
	# не больше BALLISTA_INFANTRY_MAX обычных бойцов за выстрел (0 — вся линия)
	var cap: int = int(_UCfg.BALLISTA_INFANTRY_MAX)
	var want_lo: int = 9 if cap <= 0 else mini(cap, in_band)
	var want_hi: int = 11 if cap <= 0 else mini(cap, in_band)
	verdict("C2 линия (клеток %d): погибших %d-%d — потолок по пехоте %d" % [_UCfg.BALLISTA_CELLS_FWD + _UCfg.BALLISTA_CELLS_BACK + 1, want_lo, want_hi, cap],
		dead >= want_lo and dead <= want_hi, "погибло %d, в полосе стояло %d" % [dead, in_band])
	if cap <= 0 and survived_in > 0:
		off_line += 100
	verdict("C3 погибшие только на линии ±0.7 м (выживших в полосе %d — сверх потолка)" % survived_in, off_line == 0,
		"вне линии/выжившие в полосе: %d" % off_line)
	_kill_all(men)
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)

func _d_far() -> void:
	print("\n═════ D. ДАЛЕКО: ТОЧНОСТЬ ═════")
	await _wipe(ARENA, 55.0)
	var tw := await _tower_at(ARENA)
	tw.call("ballista_apply", true, 0)
	await pframes(2)
	var acc: float = await _accuracy(tw, 30.0, 40, 3305)
	verdict("D1 на 30 м попаданий 35-65 %% (ожидание %.0f %%)" % (_UCfg.ballista_accuracy(30.0) * 100.0),
		acc >= 0.35 and acc <= 0.65, "%.0f %% из 40" % (acc * 100.0))
	# Промах ложится в 2-5 м от прицела
	var mod = tw.call("ballista_module")
	var foe := _spawn("goblin_spearman", GF, tw.global_position + Vector3(20, 0, 0))
	await pframes(2)
	var ok := true
	for i in range(10):
		mod.fire_at(foe, 1.0, 0, true, true)
		var d: float = Vector2(mod.last_impact.x - foe.global_position.x,
			mod.last_impact.z - foe.global_position.z).length()
		if d < _UCfg.BALLISTA_MISS_R.x - 0.01 or d > _UCfg.BALLISTA_MISS_R.y + 0.01:
			ok = false
	verdict("D2 промах ложится в %.0f-%.0f м от прицела" % [_UCfg.BALLISTA_MISS_R.x, _UCfg.BALLISTA_MISS_R.y], ok)
	foe.take_frac_damage(10.0)
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)

## Выстрел с настоящим полётом: ждём, пока болт долетит
func _shot_wait(mod, tgt: Unit) -> void:
	mod.fire_at(tgt, 1.0, 1, false, false)
	var t := 0
	while int(mod.bolts_in_flight()) > 0 and t < 240:
		await get_tree().physics_frame
		t += 1
	await pframes(2)

func _e_troll() -> void:
	print("\n═════ E. ТРОЛЛЬ: ТРИ ПОПАДАНИЯ ═════")
	await _wipe(ARENA, 55.0)
	var tw := await _tower_at(ARENA)
	tw.call("ballista_apply", true, 0)
	await pframes(2)
	var tr := _spawn("troll", GF, tw.global_position + Vector3(15, 0, 0))
	await pframes(3)
	var mod = tw.call("ballista_module")
	await _shot_wait(mod, tr)
	var hp1: float = tr.current_health if is_instance_valid(tr) else -1.0
	var alive1: bool = is_instance_valid(tr) and not tr.is_dead()
	await _shot_wait(mod, tr)
	var alive2: bool = is_instance_valid(tr) and not tr.is_dead()
	var hp2: float = tr.current_health if is_instance_valid(tr) else -1.0
	await _shot_wait(mod, tr)
	var dead3: bool = not is_instance_valid(tr) or tr.is_dead()
	verdict("E1 тролль жив после 1-го и 2-го попадания", alive1 and alive2,
		"запас %.0f → %.0f из %.0f" % [hp1, hp2, tr.max_health if is_instance_valid(tr) else 0.0])
	verdict("E2 третье попадание добивает", dead3)
	if is_instance_valid(tr) and not tr.is_dead():
		tr.take_frac_damage(10.0)
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)

func _f_rider() -> void:
	print("\n═════ F. СВИНОВСАДНИК: С ОДНОГО ═════")
	await _wipe(ARENA, 55.0)
	var tw := await _tower_at(ARENA)
	tw.call("ballista_apply", true, 0)
	await pframes(2)
	var rd := _spawn("goblin_rider", GF, tw.global_position + Vector3(14, 0, 3))
	var sp := _spawn("goblin_spearman", GF, tw.global_position + Vector3(-12, 0, -4))
	await pframes(3)
	var mod = tw.call("ballista_module")
	await _shot_wait(mod, rd)
	verdict("F1 свиновсадник погиб с одного попадания", not is_instance_valid(rd) or rd.is_dead())
	await _shot_wait(mod, sp)
	verdict("F2 гоблин-копейщик погиб с одного попадания", not is_instance_valid(sp) or sp.is_dead())
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)

func _g_upgrades() -> void:
	print("\n═════ G. УЛУЧШЕНИЯ ПЕРЕЗАРЯДКИ ═════")
	await _wipe(ARENA, 55.0)
	var tw := await _tower_at(ARENA)
	verdict("G0 без баллисты улучшение не заказать", not bool(tw.call("ballista_upgrade_start")))
	tw.call("ballista_apply", true, 0)
	var base: float = float(tw.call("ballista_reload_sec"))
	verdict("G1 база = BALLISTA_RELOAD_SEC", is_equal_approx(base, _UCfg.BALLISTA_RELOAD_SEC))
	var gold0: float = ResourceManager.get_amount(F, Constants.RESOURCE_GOLD)
	verdict("G2 заказ первой ступени принят, цена списана", bool(tw.call("ballista_upgrade_start"))
		and ResourceManager.get_amount(F, Constants.RESOURCE_GOLD) < gold0)
	var lv0: Dictionary = _UCfg.BALLISTA_UPG_LEVELS[0]
	var t := 0
	while int(tw.get("ballista_level")) < 1 and t < int(float(lv0["time"]) * 60.0) + 900:
		await pframes(10)
		t += 10
	var r1: float = float(tw.call("ballista_reload_sec")) / base
	tw.call("ballista_apply", true, 2)
	var r2: float = float(tw.call("ballista_reload_sec")) / base
	tw.call("ballista_apply", true, 3)
	var r3: float = float(tw.call("ballista_reload_sec")) / base
	verdict("G3 ступень I по таймеру: перезарядка −20 %", int(tw.get("ballista_level")) >= 1
		and absf(r1 - 0.80) < 0.005, "×%.3f" % r1)
	verdict("G4 ступени II и III: −35 % и −50 %", absf(r2 - 0.65) < 0.005 and absf(r3 - 0.50) < 0.005,
		"×%.3f, ×%.3f" % [r2, r3])
	verdict("G5 предел — заказ заперт", not bool(tw.call("ballista_upgrade_start"))
		and (tw.call("ballista_upgrade_next") as Dictionary).is_empty())
	# Перезарядка после выстрела — та же, что у ступени
	var foe := _spawn("goblin_spearman", GF, tw.global_position + Vector3(10, 0, 0))
	await pframes(4)
	var mod = tw.call("ballista_module")
	mod.reload_left = 0.0
	var w := 0
	var s0: int = int(mod.shots)
	while int(mod.shots) == s0 and w < 180:
		await get_tree().physics_frame
		w += 1
	verdict("G6 сама стреляет, перезарядка ступени III = %.1f с" % (base * 0.5),
		int(mod.shots) > s0 and absf(float(mod._reload_total) - base * 0.5) < 0.01,
		"выстрелов %d, перезарядка %.2f" % [int(mod.shots) - s0, float(mod._reload_total)])
	if is_instance_valid(foe) and not foe.is_dead():
		foe.take_frac_damage(10.0)
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)

func _h_toggle() -> void:
	print("\n═════ H. ТУМБЛЕР ВЫКЛЮЧЕН ═════")
	await _wipe(ARENA, 55.0)
	var tw := await _tower_at(ARENA)
	tw.call("ballista_apply", true, 0)
	await pframes(4)
	var mod = tw.call("ballista_module")
	_GS._ballistae = false
	var foe := _spawn("goblin_spearman", GF, tw.global_position + Vector3(12, 0, 0))
	mod.reload_left = 0.0
	var s0: int = int(mod.shots)
	await pframes(120)
	var spr = mod.sprite()
	verdict("H1 выключено — не стреляет", int(mod.shots) == s0, "выстрелов %d" % (int(mod.shots) - s0))
	verdict("H2 выключено — не рисуется", spr == null or not (spr as Node3D).visible)
	_GS._ballistae = true
	await pframes(90)
	verdict("H3 включили — снова стреляет и видна", int(mod.shots) > s0 and mod.sprite() != null
		and (mod.sprite() as Node3D).visible)
	if is_instance_valid(foe) and not foe.is_dead():
		foe.take_frac_damage(10.0)
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)

func _i_save() -> void:
	print("\n═════ I. СОХРАНЕНИЕ ═════")
	await _wipe(ARENA, 55.0)
	var tw := await _tower_at(ARENA)
	var tw2 := await _tower_at(ARENA + Vector3(12, 0, 0))
	tw.call("ballista_apply", true, 2)
	var cap: Array = _Save._capture_buildings(main)
	var rec: Dictionary = {}
	var rec2: Dictionary = {}
	for r in cap:
		var d: Dictionary = r
		if String(d.get("id", "")) != "tower":
			continue
		var p: Vector3 = d["pos"]
		if p.distance_to(tw.global_position) < 0.1:
			rec = d
		elif p.distance_to(tw2.global_position) < 0.1:
			rec2 = d
	verdict("I1 в слепке баллиста со ступенью", int(rec.get("ballista", -1)) == 2, str(rec.get("ballista", "нет")))
	verdict("I2 у башни без баллисты поля нет (старый формат)", not rec2.has("ballista"))
	tw.take_damage(tw.max_health * 10.0)
	tw2.take_damage(tw2.max_health * 10.0)
	await pframes(3)
	rec["pos"] = ARENA + Vector3(0, 0, 14)
	rec2["pos"] = ARENA + Vector3(12, 0, 14)
	var made: Array = _Save._restore_buildings(main, [rec, rec2])
	await pframes(4)
	var a = made[0]
	var b = made[1]
	verdict("I3 из слепка баллиста встала с ступенью II", a != null and bool(a.call("ballista_installed"))
		and int(a.get("ballista_level")) == 2)
	verdict("I4 старая запись — башня без баллисты, лучников принимает", b != null
		and not bool(b.call("ballista_installed")) and (b as Castle).garrison_accepts("archer"))
	for x in made:
		if x != null and is_instance_valid(x):
			(x as Building).take_damage((x as Building).max_health * 10.0)
	await pframes(3)

func _j_range() -> void:
	print("\n═════ J. ДАЛЬНОСТЬ ═════")
	await _wipe(ARENA, 55.0)
	var tw := await _tower_at(ARENA)
	tw.call("ballista_apply", true, 0)
	await pframes(3)
	var mod = tw.call("ballista_module")
	var r: float = _UCfg.BALLISTA_RANGE
	var far := _spawn("goblin_spearman", GF, tw.global_position + Vector3(r + 1.0, 0, 0))
	mod.reload_left = 0.0
	var s0: int = int(mod.shots)
	await pframes(90)
	verdict("J1 цель в %.0f м не обстреливается" % (r + 1.0), int(mod.shots) == s0,
		"выстрелов %d" % (int(mod.shots) - s0))
	var near := _spawn("goblin_spearman", GF, tw.global_position + Vector3(0, 0, r - 1.0))
	var w := 0
	while int(mod.shots) == s0 and w < 180:
		await get_tree().physics_frame
		w += 1
	verdict("J2 цель в %.0f м обстреливается" % (r - 1.0), int(mod.shots) > s0,
		"за %d физкадров" % w)
	for u in [far, near]:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_frac_damage(10.0)
	tw.take_damage(tw.max_health * 10.0)
	await pframes(3)
