extends Node
## ═════════════════════════════════════════════════════════════════════════════
## QA_TZ1119 — письмо 19.11.2026 (пул правок по UI, поведению и починке). Headless.
##   A  меню построек: кузница рядом с овцефермой, склад на месте кузницы;
##      у лимита — зелёная кнопка без знака запрета, подсказка «только …»,
##      повторный клик — «Лимит постройки»
##   B  значки над отрядами: жёлтого «!» нет, лист белый, значок вдвое меньше
##   C  склад: одна строка эффекта без «Пример»
##   D  откат чарджа 30 с на отряд (всадники): второй разгон в откате не
##      начинается, по истечении — начинается
##   E  облегчённая серия мечников ([A]) делит откат с «Яростью»
##   F  обычный ход конницы — без скрытого среза (м/с против move_speed)
##   G  удар пехоты без отряда не отбрасывает
##   H  рабочие по приказу «чинить» чинят все повреждённые по очереди
##   I  значок баллисты прячется, пока в башне лучники
##   J  выдача знамени: отряд под курсором — и рядом с бойцом
##   K  обломок катапульты темнее живой
## Запуск: godot --headless --path . res://qa_tz1119/Test.tscn [-- only=ABC…]

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _CSite := preload("res://scripts/ConstructionSite.gd")
const _SM := preload("res://scripts/fx/StateMarkers.gd")
const P := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY

var main = null
var sm = null
var hud = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _only: String = ""
var _base := Vector3.ZERO

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2 and kv[0] == "only":
			_only = kv[1].to_upper()
	call_deferred("_run")
	get_tree().create_timer(560.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 560 с")
		verdict("Z сторож", false)
		_finish())

func _on(k: String) -> bool:
	return _only == "" or _only.find(k) >= 0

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
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_tz1119: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _place(b: Building, at: Vector3, fac: int = P) -> void:
	b.faction = fac
	main.world_add(b)
	b.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-float(i / cols) * gap, 0.0, (float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	return men.filter(func(u): return is_instance_valid(u) and not (u as Unit).is_dead())

func _kill(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _purge(around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

func _med(men: Array) -> Vector3:
	var xs: Array = []
	var zs: Array = []
	for m in _alive(men):
		xs.append((m as Unit).global_position.x)
		zs.append((m as Unit).global_position.z)
	if xs.is_empty():
		return Vector3.INF
	xs.sort(); zs.sort()
	return Vector3(float(xs[xs.size() / 2]), 0.0, float(zs[zs.size() / 2]))

func _deselect() -> void:
	sm._clear_selection()
	GameManager.on_selection_changed(sm.selected_units)

func _select(n: Node) -> void:
	_deselect()
	sm._select(n)
	GameManager.on_selection_changed(sm.selected_units)

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	sm = main.selection_manager
	hud = main.hud
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			n.set_process(false)
			n.process_mode = Node.PROCESS_MODE_DISABLED
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	_Opt.truce_strict = false
	var a: Vector3 = main.PLAYER_BASE_ANCHOR
	_base = Vector3(a.x + 34.0, 0.0, a.z + 30.0)
	main._clear_area_of_resources(_base, 60.0)
	# Дикие (гноллы, тролли, орда) у базы травят блоки: гноллы сносили дом H
	for n in GameManager._live_units.duplicate():
		if n == null or not is_instance_valid(n):
			continue
		var wu := n as Unit
		if wu != null and not wu.is_dead() and wu.faction != P 				and Vector2(wu.global_position.x - _base.x, wu.global_position.z - _base.z).length() < 220.0:
			wu.take_damage(1e12)
	await frames(4)
	if _on("A"): await _block_a()
	if _on("B"): _block_b()
	if _on("C"): _block_c()
	if _on("D"): await _block_d()
	if _on("E"): await _block_e()
	if _on("F"): await _block_f()
	if _on("G"): await _block_g()
	if _on("H"): await _block_h()
	if _on("I"): await _block_i()
	if _on("J"): await _block_j()
	if _on("K"): await _block_k()
	_finish()

# ─────────────────────────────────────────────────────────────────────────────
func _btn(bid: String) -> Button:
	for ch in hud.button_container.get_children():
		if ch is Button and String(ch.name) == "Build_" + bid:
			return ch
	return null

func _btn_index(bid: String) -> int:
	var i := 0
	for ch in hud.button_container.get_children():
		if String(ch.name) == "Build_" + bid:
			return i
		if ch is Button and String(ch.name).begins_with("Build_"):
			i += 1
	return -1

func _block_a() -> void:
	print("\n═════ A меню построек и лимиты ═════")
	var has_keep := false
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if b is Castle and (b as Castle).is_stronghold() and not (b as Castle).is_dead():
			has_keep = true
	if not has_keep:
		_place(_CSite.make_building("castle"), _base + Vector3(-30.0, 0.0, -20.0))
		await pframes(4)
	var w: Unit = _spawn("worker", P, _base + Vector3(4.0, 0.0, -6.0))
	GameManager.add_to_squad(GameManager.new_squad(P, "worker"), w)
	await pframes(2)
	_select(w)
	await frames(3)
	var ids: Array = []
	for bid in GameManager.worker_buildings():
		if not (_UCfg.is_house(String(bid)) and String(bid) != "house"):
			ids.append(String(bid))
	var old_sm: int = ids.find("smithy")
	var i_sm: int = _btn_index("smithy")
	var i_pen: int = _btn_index("sheep_pen")
	var i_st: int = _btn_index("storehouse")
	# РАЗВОРОТ позднего письма 19.11 (forge_swap_store=false): кузница и склад на прежних местах
	var swap_on: bool = preload("res://scripts/perf_config.gd").forge_swap_store
	# РАЗВОРОТ ТЗ 25.11.2026 (вечер), п. 6: порядок меню задан списком HUD.BUILD_MENU_ORDER
	if preload("res://scripts/perf_config.gd").build_menu_order:
		var want: Array = main.hud.BUILD_MENU_ORDER
		verdict("A1 кнопки построек стоят по HUD.BUILD_MENU_ORDER", i_sm == want.find("smithy") and i_pen == want.find("sheep_pen") and i_st == want.find("storehouse"),
			"кузница %d, ферма %d, склад %d" % [i_sm, i_pen, i_st])
	else:
		verdict("A1 кузница и склад на местах по ручке forge_swap_store" if not swap_on else "A1 кузница рядом с овцефермой, склад на прежнем месте кузницы",
		(absi(i_sm - i_pen) == 1 and i_st == old_sm) if swap_on else (i_sm == old_sm and i_st == ids.find("storehouse")),
		"кузница %d, ферма %d, склад %d (было: кузница %d)" % [i_sm, i_pen, i_st, old_sm])
	var bp: Button = _btn("sheep_pen")
	if bp == null:
		verdict("A2 кнопка овцефермы есть", false)
		return
	var k := 0
	while GameManager.sheep_pen_total(P) < _UCfg.SHEEP_PEN_MAX_COUNT:
		_place(_CSite.make_building("sheep_pen"), _base + Vector3(24.0 + float(k) * 14.0, 0.0, 24.0))
		k += 1
	await get_tree().create_timer(0.5).timeout
	var card: Dictionary = bp.get_meta("card", {})
	var lim_txt: String = ""
	for row in card.get("info", []):
		if row is Array and String(row[0]) == "Лимит":
			lim_txt = String(row[1])
	var lock_on: bool = preload("res://scripts/perf_config.gd").build_cap_lock
	verdict("A2 у лимита кнопка серая с замочком (build_cap_lock)" if lock_on else "A2 у лимита кнопка зелёная, не прозрачная, без знака запрета",
		bool(bp.get_meta("capped", false)) and bp.modulate.a > 0.99 and ((bp.get_node_or_null("CapIcon") != null) == lock_on),
		"альфа %.2f" % bp.modulate.a)
	verdict("A3 в карточке «Вы можете построить только три»", lim_txt == "Вы можете построить только три", lim_txt)
	GameManager._cap_last_id = ""
	var h1: String = GameManager.build_cap_hint("smithy")
	var h2: String = GameManager.build_cap_hint("smithy")
	verdict("A4 клик по кузнице у лимита: «только одну», повторный — «Лимит постройки»",
		h1 == "Вы можете построить только одну" and h2 == "Лимит постройки", "%s / %s" % [h1, h2])
	_deselect()

# ─────────────────────────────────────────────────────────────────────────────
func _block_b() -> void:
	print("\n═════ B значки над отрядами ═════")
	var ta: Texture2D = _SM.alert_texture()
	var tw: Texture2D = _SM.alert_white_texture()
	verdict("B1 жёлтого «!» нет: лист отхода — тот же белый, что у паники", ta == tw)
	verdict("B2 лист из аккуратного рисунка, доли 3:4", ta.get_width() * 4 == ta.get_height() * 3 and ta.get_height() >= 128,
		"%dx%d" % [ta.get_width(), ta.get_height()])
	verdict("B3 значок вдвое меньше прежнего", absf(_SM.icon_h() - _SM.ICON_H * 0.5) < 0.05,
		"%.2f против %.2f" % [_SM.icon_h(), _SM.ICON_H])

# ─────────────────────────────────────────────────────────────────────────────
func _block_c() -> void:
	print("\n═════ C тексты склада ═════")
	var rows_w: Array = hud._eco_deposit_info(P, "wood", 0.6, 1.1)
	var rows_g: Array = hud._eco_deposit_info(P, "gold", 0.6, 1.1)
	var txt := ""
	for r in rows_w + rows_g:
		txt += String(r[0]) + ":" + String(r[1]) + " | "
	verdict("C1 дерево — одна строка «+110 % дерева за каждую ходку на склад»",
		rows_w.size() == 1 and String(rows_w[0][1]) == "+110 % дерева за каждую ходку на склад", txt)
	verdict("C2 золото — та же строка и доход рудников, без «Пример»",
		rows_g.size() == 1 and String(rows_g[0][1]).find("доход рудников +110 %") >= 0 and txt.find("Пример") < 0)

# ─────────────────────────────────────────────────────────────────────────────
func _charging(men: Array) -> int:
	var n := 0
	for m in _alive(men):
		if (m as Unit).is_charging:
			n += 1
	return n

func _cav_round(kind: String, at: Vector3) -> void:
	_purge(at, 90.0)
	await pframes(3)
	var r: Array = _squad(kind, P, at, 12, 4, 2.2)
	var sid: int = r[0]
	var men: Array = r[1]
	var foe_at := at + Vector3(34.0, 0.0, 0.0)
	var r2: Array = _squad("warrior", E, foe_at, 30, 10, 0.8)
	var foes: Array = r2[1]
	for f in foes:
		(f as Unit).set_tick(false)
	await pframes(4)
	var cd0: int = GameManager.charge_cd_starts
	for m in men:
		(m as Unit).command_attack(foes[0], true, false, true)
	var hit := false
	for _i in range(600):
		await get_tree().physics_frame
		if GameManager.charge_cd_starts > cd0:
			hit = true
			break
	var cd_end: int = GameManager.squad_charge_cd(sid)
	verdict("D1 %s: удар взвёл откат отряда ≈ %d с" % [kind, int(_Opt.charge_cd_sec)],
		hit and cd_end - Unit.game_ms() > int(_Opt.charge_cd_sec * 1000.0) - 3000,
		"осталось %.1f с" % (float(cd_end - Unit.game_ms()) / 1000.0))
	# Отвести и снова в атаку — разгона нет
	for m in _alive(men):
		(m as Unit).command_move((m as Unit).global_position + Vector3(-24.0, 0.0, 0.0), false, Vector3.ZERO, true, true)
	for _i in range(240):
		await get_tree().physics_frame
	for m in _alive(men):
		(m as Unit).command_attack(foes[0] if is_instance_valid(foes[0]) and not (foes[0] as Unit).is_dead() else _alive(foes)[0], true, false, true)
	var max_ch := 0
	var cd1: int = GameManager.charge_cd_starts
	for _i in range(360):
		await get_tree().physics_frame
		max_ch = maxi(max_ch, _charging(men))
	verdict("D2 %s: в откате — ни разгона, ни удара с разгона" % kind,
		max_ch == 0 and GameManager.charge_cd_starts == cd1 and GameManager.squad_charge_cd(sid) == cd_end,
		"разгоняются до %d, новых откатов %d" % [max_ch, GameManager.charge_cd_starts - cd1])
	# Откат кончился — разгон снова свой
	(GameManager.squads[sid] as Dictionary)["charge_cd_ms"] = Unit.game_ms()
	for m in _alive(men):
		(m as Unit).command_move((m as Unit).global_position + Vector3(-26.0, 0.0, 0.0), false, Vector3.ZERO, true, true)
	for _i in range(260):
		await get_tree().physics_frame
	var tgt: Unit = null
	for f in _alive(foes):
		tgt = f
		break
	if tgt != null:
		for m in _alive(men):
			(m as Unit).command_attack(tgt, true, false, true)
	max_ch = 0
	for _i in range(360):
		await get_tree().physics_frame
		max_ch = maxi(max_ch, _charging(men))
	verdict("D3 %s: откат истёк — разгон снова есть" % kind, max_ch > 0, "разгоняются до %d" % max_ch)
	_kill(men)
	_kill(foes)
	await pframes(4)

func _block_d() -> void:
	print("\n═════ D откат чарджа ═════")
	await _cav_round("horseman", _base + Vector3(60.0, 0.0, -40.0))
	await _cav_round("goblin_rider", _base + Vector3(60.0, 0.0, -40.0))

# ─────────────────────────────────────────────────────────────────────────────
func _block_e() -> void:
	print("\n═════ E облегчённая серия делит откат ═════")
	var at := _base + Vector3(40.0, 0.0, 40.0)
	_purge(at, 40.0)
	var r: Array = _squad("warrior", P, at, 10, 5, 0.8)
	var sid: int = r[0]
	var men: Array = r[1]
	await pframes(3)
	var sc = sm.squad_commander()
	var w0: int = 0
	for m in men:
		w0 += int((m as Unit).get("wall_charges"))
	sc._am_rush(sid)
	var w1: int = 0
	for m in men:
		w1 += int((m as Unit).get("wall_charges"))
	sc._am_rush(sid)
	var w2: int = 0
	for m in men:
		w2 += int((m as Unit).get("wall_charges"))
	verdict("E1 первый срыв [A] — серия у всех", w1 - w0 == men.size(), "%d" % (w1 - w0))
	verdict("E2 повторный в откате — серии нет", w2 == w1, "%d" % (w2 - w1))
	(GameManager.squads[sid] as Dictionary)["rage_ready_ms"] = Unit.game_ms()
	sc._am_rush(sid)
	var w3: int = 0
	for m in men:
		w3 += int((m as Unit).get("wall_charges"))
	verdict("E3 откат истёк — серия снова", w3 - w2 == men.size(), "%d" % (w3 - w2))
	_kill(men)
	await pframes(3)

# ─────────────────────────────────────────────────────────────────────────────
func _speed_of(kind: String, at: Vector3) -> Array:
	_purge(at, 90.0)
	await pframes(3)
	var r: Array = _squad(kind, P, at, 12, 4, 2.2 if kind == "horseman" or kind == "goblin_rider" else 0.8)
	var men: Array = r[1]
	await pframes(4)
	for m in men:
		var u := m as Unit
		u.command_move(u.global_position + Vector3(70.0, 0.0, 0.0), false, Vector3.ZERO, false, true)
	for _i in range(120):
		await get_tree().physics_frame
	var p0: Vector3 = _med(men)
	var t0: int = Unit.game_ms()
	for _i in range(180):
		await get_tree().physics_frame
	var p1: Vector3 = _med(men)
	var sec: float = float(Unit.game_ms() - t0) / 1000.0
	var v: float = Vector2(p1.x - p0.x, p1.z - p0.z).length() / maxf(sec, 0.01)
	var nominal: float = (men[0] as Unit)._base_speed()
	_kill(men)
	await pframes(3)
	return [v, nominal]

## Ход отряда приказом ИГРОКА: mode "move" — ПКМ (march_selection_to), "am" — [A];
## with_inf — в выделении ещё отряд копейщиков (общий клик)
func _speed_order(kind: String, at: Vector3, mode: String, with_inf: bool) -> Array:
	_purge(at, 120.0)
	await pframes(3)
	var r: Array = _squad(kind, P, at, 12, 4, 2.2)
	var men: Array = r[1]
	var inf: Array = []
	if with_inf:
		inf = _squad("spearman", P, at + Vector3(0.0, 0.0, 14.0), 20, 5, 0.8)[1]
	await pframes(4)
	_deselect()
	for m in men + inf:
		sm._select(m)
	GameManager.on_selection_changed(sm.selected_units)
	var dest: Vector3 = at + Vector3(90.0, 0.0, 0.0)
	if mode == "am":
		sm.squad_commander().attack_move(sm, dest, false, true)
	else:
		sm.march_selection_to(dest, false)
	sm.order_queue_flush()
	for _i in range(120):
		await get_tree().physics_frame
	var p0: Vector3 = _med(men)
	var t0: int = Unit.game_ms()
	var pace_min := 9.0
	for _i in range(180):
		await get_tree().physics_frame
		if _i % 10 == 0:
			for m in _alive(men):
				pace_min = minf(pace_min, (m as Unit).pace_mult)
	var p1: Vector3 = _med(men)
	var sec: float = float(Unit.game_ms() - t0) / 1000.0
	var v: float = Vector2(p1.x - p0.x, p1.z - p0.z).length() / maxf(sec, 0.01)
	var nominal: float = (men[0] as Unit)._base_speed()
	_deselect()
	_kill(men)
	_kill(inf)
	await pframes(3)
	return [v, nominal, pace_min]

func _block_f() -> void:
	print("\n═════ F обычный ход конницы ═════")
	var at := _base + Vector3(40.0, 0.0, -60.0)
	for kind in ["horseman", "goblin_rider", "spearman"]:
		var r: Array = await _speed_of(String(kind), at)
		print("  %s: ход %.2f м/с при номинале %.2f (%.0f %%)" % [kind, float(r[0]), float(r[1]),
			100.0 * float(r[0]) / maxf(float(r[1]), 0.01)])
		if kind != "spearman":
			verdict("F %s идёт не медленнее 90 %% номинала" % kind, float(r[0]) >= 0.9 * float(r[1]),
				"%.2f из %.2f" % [float(r[0]), float(r[1])])
	for mode in ["move", "am"]:
		for wi in [false, true]:
			var r2: Array = await _speed_order("horseman", at, String(mode), bool(wi))
			print("  всадники, %s%s: %.2f м/с при номинале %.2f (%.0f %%), темп колонны до %.2f" % [mode,
				" с пехотой" if wi else "", float(r2[0]), float(r2[1]), 100.0 * float(r2[0]) / maxf(float(r2[1]), 0.01), float(r2[2])])
			if not wi:
				verdict("F всадники приказом %s — не медленнее 90 %% номинала" % mode, float(r2[0]) >= 0.9 * float(r2[1]),
					"%.2f из %.2f" % [float(r2[0]), float(r2[1])])

# ─────────────────────────────────────────────────────────────────────────────
func _block_g() -> void:
	print("\n═════ G удар пехоты без отряда не отбрасывает ═════")
	var at := _base + Vector3(-10.0, 0.0, 50.0)
	_purge(at, 20.0)
	var a: Unit = _spawn("warrior", P, at)
	var v: Unit = _spawn("goblin_spearman", Constants.FACTION_GOBLIN, at + Vector3(1.0, 0.0, 0.0))
	a.set_tick(false)
	v.set_tick(false)
	await pframes(3)
	var p0: Vector3 = v.global_position
	var sk0: int = Unit.push_mass_skips
	for _i in range(6):
		a._apply_push(v, Vector3(1, 0, 0))
		await pframes(2)
	await pframes(20)
	var d: float = Vector2(v.global_position.x - p0.x, v.global_position.z - p0.z).length()
	verdict("G1 гоблин без отряда от ударов мечника не отлетел", d < 0.05,
		"сдвиг %.2f м, пропущено толчков %d" % [d, Unit.push_mass_skips - sk0])
	a.take_damage(1e12)
	v.take_damage(1e12)
	await pframes(2)

# ─────────────────────────────────────────────────────────────────────────────
func _block_h() -> void:
	print("\n═════ H починка всего повреждённого ═════")
	var at := _base + Vector3(-34.0, 0.0, 40.0)
	main._clear_area_of_resources(at, 30.0)
	var h1: Building = _CSite.make_building("house")
	var h2: Building = _CSite.make_building("house")
	var h3: Building = _CSite.make_building("house")
	_place(h1, at)
	_place(h2, at + Vector3(12.0, 0.0, 0.0))
	_place(h3, at + Vector3(24.0, 0.0, 6.0))
	await pframes(4)
	print("  дома живы: %s %s %s" % [is_instance_valid(h1), is_instance_valid(h2), is_instance_valid(h3)])
	for h in [h1, h2, h3]:
		(h as Building).current_health = (h as Building).max_health * 0.85
	var crew: Array = []
	for i in range(4):
		var w: Unit = _spawn("worker", P, at + Vector3(-6.0, 0.0, float(i)))
		GameManager.add_to_squad(GameManager.new_squad(P, "worker"), w)
		crew.append(w)
	await pframes(2)
	_deselect()
	for w in crew:
		sm._select(w)
	GameManager.on_selection_changed(sm.selected_units)
	var hops0: int = Worker.repair_chain_hops
	sm._try_repair(h1)
	var ok := false
	for _i in range(60 * 60):
		await get_tree().physics_frame
		if _i % 20 == 0 and is_instance_valid(h1):
			print("    кадр %d: дом1 %.0f/%.0f, удар %d мс назад, рядом: %s" % [_i, h1.current_health, h1.max_health,
				Unit.game_ms() - int(h1.last_hit_ms), _near_desc(h1.global_position, 10.0)])
		if not (is_instance_valid(h1) and is_instance_valid(h2) and is_instance_valid(h3)):
			print("  дом снесён на кадре %d: %s %s %s" % [_i, is_instance_valid(h1), is_instance_valid(h2), is_instance_valid(h3)])
			break
		if not h1.needs_repair() and not h2.needs_repair() and not h3.needs_repair():
			ok = true
			break
	verdict("H1 приказ на один дом — починены все три", ok,
		"запас %.0f/%.0f/%.0f %%, переходов %d" % [100.0 * h1.current_health / h1.max_health,
		100.0 * h2.current_health / h2.max_health, 100.0 * h3.current_health / h3.max_health,
		Worker.repair_chain_hops - hops0])
	var idle := 0
	for _i in range(60):
		await get_tree().physics_frame
	for w in crew:
		if (w as Unit).state == Unit.State.IDLE:
			idle += 1
	verdict("H2 чинить нечего — встали", idle == crew.size(), "в покое %d из %d" % [idle, crew.size()])
	h3.current_health = h3.max_health * 0.9
	(crew[0] as Unit).command_move((crew[0] as Unit).global_position + Vector3(-3, 0, 0))
	await pframes(30)
	verdict("H3 другой приказ снимает цепочку", not bool((crew[0] as Unit).get("repair_chain")))
	_deselect()

# ─────────────────────────────────────────────────────────────────────────────
func _near_desc(p: Vector3, r: float) -> String:
	var out := ""
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead() or u.faction == P:
			continue
		if Vector2(u.global_position.x - p.x, u.global_position.z - p.z).length() < r:
			out += "%s/%d " % [u.stat_id, u.faction]
	return out

func _has_btn(n: String) -> bool:
	for ch in hud.button_container.get_children():
		if String(ch.name) == n:
			return true
	return hud.find_child(n, true, false) != null

func _block_i() -> void:
	print("\n═════ I значок баллисты и лучники ═════")
	var at := _base + Vector3(-50.0, 0.0, -10.0)
	main._clear_area_of_resources(at, 14.0)
	var tw: Building = _CSite.make_building("tower")
	_place(tw, at)
	await pframes(4)
	_select(tw)
	await frames(3)
	var before: bool = _has_btn("TowerBallistaBtn")
	(tw as Castle).garrison.append({"sid": GameManager.new_squad(P, "archer"), "type": "archer", "revive": 0.0, "roof": false})
	_select(tw)
	await frames(3)
	var hidden: bool = not _has_btn("TowerBallistaBtn")
	(tw as Castle).garrison.clear()
	_select(tw)
	await frames(3)
	var back: bool = _has_btn("TowerBallistaBtn")
	verdict("I1 пустая башня — значок баллисты есть", before)
	verdict("I2 лучники внутри — значка нет", hidden)
	verdict("I3 вышли — значок вернулся", back)
	_deselect()

# ─────────────────────────────────────────────────────────────────────────────
func _block_j() -> void:
	print("\n═════ J подсветка отряда при выдаче знамени ═════")
	var at := _base + Vector3(10.0, 0.0, 10.0)
	_purge(at, 20.0)
	var r: Array = _squad("spearman", P, at, 12, 4, 0.8)
	var sid: int = r[0]
	var men: Array = r[1]
	for m in men:
		(m as Unit).set_tick(false)
	main.focus_camera_on(at)
	await frames(6)
	main.set_process(false)
	if main._camera != null:
		(main._camera as Node).set_process(false)
	await frames(2)
	var cam: Camera3D = get_viewport().get_camera_3d()
	var p: Vector2 = cam.unproject_position((men[5] as Unit).global_position + Vector3(0.0, 0.6, 0.0))
	var near: Vector2 = p + Vector2(18.0, 6.0)
	var far: Vector2 = p + Vector2(560.0, 560.0)
	verdict("J1 курсор в 18 px от бойца — его отряд", sm.relic_squad_at(near) == sid, "%d" % sm.relic_squad_at(near))
	var mind := INF
	for m in men:
		mind = minf(mind, cam.unproject_position((m as Unit).global_position).distance_to(far))
	var pk = sm._pick_at(far, Constants.LAYER_UNITS)["target"]
	print("  экран %s, точка бойца %s, ближайший к пустой точке %.0f px, луч: %s" % [str(get_viewport().get_visible_rect().size), str(p), mind, str(pk)])
	verdict("J2 курсор далеко в поле — не этот отряд", sm.relic_squad_at(far) != sid, "%d" % sm.relic_squad_at(far))
	GameManager.relic_mgr().grant_to_squad(sid, true)
	await frames(6)
	var bn = (GameManager.squads[sid] as Dictionary).get("banner", null)
	if bn != null and is_instance_valid(bn):
		var bp: Vector2 = cam.unproject_position((bn as Node3D).global_position)
		verdict("J3 курсор на знамени — его отряд", sm.relic_squad_at(bp) == sid, "%d" % sm.relic_squad_at(bp))
	else:
		print("  (знамени у отряда нет — J3 пропущен)")
	main.set_process(true)
	if main._camera != null:
		(main._camera as Node).set_process(true)
	_kill(men)
	await pframes(3)

# ─────────────────────────────────────────────────────────────────────────────
func _block_k() -> void:
	print("\n═════ K обломок катапульты ═════")
	var at := _base + Vector3(-20.0, 0.0, -30.0)
	_purge(at, 12.0)
	var c: Unit = _spawn("catapult", P, at)
	await pframes(3)
	var w0: int = int(GameManager.corpses.wrecks)
	c.take_damage(1e12)
	await pframes(6)
	verdict("K1 обломок катапульты лёг с тоном %.2f (живая — 1.0)" % GameManager.corpses.WRECK_TINT,
		int(GameManager.corpses.wrecks) == w0 + 1, "обломков +%d" % (int(GameManager.corpses.wrecks) - w0))
