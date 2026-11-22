extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_sandbox — DEV SANDBOX (ТЗ 02.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
##   A ЧИСТАЯ КАРТА — ни ресурсов, ни построек, ни бойцов; ИИ и туман сняты,
##     интерфейс песочницы есть.
##   B СЦЕНАРИЙ «конница против пехоты» — 4 отряда; СТАРТ — всадники в бою,
##     пехота понесла потери.
##   C ЭКВАЛАЙЗЕР — ползунок пишет в поле всадника; смертельность разброса
##     100 % против 0 % на одной и той же сцене (СБРОС → СТАРТ) даёт больше
##     павших; СБРОС ставит отряды на исходные точки.
##   D СВИНОБОСС — СТАРТ запускает таран; ползунок ширины полосы — статик конфига.
##   E ПЕХОТА «ВОЛЬНО» — СТАРТ мечникам даёт рывок (ease_rush_hits).
##   F СОХРАНИТЬ / ПО УМОЛЧАНИЮ — файл записан, числа конфига вернулись.
## Запуск: godot --headless --path . res://qa_sandbox/Test.tscn

const F := Constants.FACTION_PLAYER
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")

var main = null
var sb = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool) -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО"])

func _finish() -> void:
	print("\n═════ ИТОГ qa_sandbox: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	Engine.remove_meta("sandbox_force")
	get_tree().quit()

func _count(group: String) -> int:
	var n := 0
	for u in get_tree().get_nodes_in_group(group):
		if is_instance_valid(u) and not (u is Unit and (u as Unit).is_dead()):
			n += 1
	return n

func _alive(fac: int) -> int:
	return _count(Constants.unit_group(fac))

## Сыграть сцену: СБРОС → СТАРТ → секунд игры; ответ — павших игрока
func _play(sec: float) -> int:
	sb.reset_scene()
	await pframes(30)
	var before: int = _alive(F)
	sb.start_fight()
	await pframes(int(sec * 60.0))
	return before - _alive(F)

var _backup: Dictionary = {}

func _run() -> void:
	for p in ["user://sandbox_tuning.json", "user://sandbox_tuning_snippet.txt"]:
		_backup[p] = FileAccess.get_file_as_string(p) if FileAccess.file_exists(p) else null
	# Стенд меряет конфиг, а не числа владельца: его файл на время — в сторону
	if _backup["user://sandbox_tuning.json"] != null:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://sandbox_tuning.json"))
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	sb = main.get("dev_sandbox")
	print("═════ A. ЧИСТАЯ КАРТА ═════")
	verdict("A1 песочница поднята (Main.sandbox, узел DevSandbox)", bool(main.sandbox) and sb != null)
	if sb == null:
		_finish()
		return
	var blds := 0
	for f in range(Constants.FACTION_COUNT):
		blds += _count(Constants.building_group(f))
	var units := 0
	for f in range(Constants.FACTION_COUNT):
		units += _alive(f)
	verdict("A2 ни построек (%d), ни бойцов (%d), ни ресурсов (%d)" % [blds, units, _count("resources")],
		blds == 0 and units == 0 and _count("resources") == 0)
	verdict("A3 ИИ красных и орды стоят, туман снят",
		not main.enemy_ai.is_processing() and not main.goblin_ai.is_processing()
		and not GameManager.fog.enabled)
	verdict("A4 интерфейс: верхняя панель, две панели спавна, эквалайзер",
		sb.find_child("StartButton", true, false) != null and sb.find_child("SandboxSpawn0", true, false) != null
		and sb.find_child("SandboxSpawn1", true, false) != null and sb.find_child("SandboxEqualizer", true, false) != null)

	print("═════ A2. ЗЕРКАЛЬНЫЕ СПИСКИ СТОРОН (ТЗ 11.11.2026) ═════")
	var left: Array = []
	var right: Array = []
	for e in sb._kind_btns:
		if int(e[1]) == 0:
			left.append(String(e[2]))
		else:
			right.append(String(e[2]))
	verdict("A5 списки игрока и противника одинаковы (%d родов)" % left.size(),
		left == right and left.size() == sb.KINDS.size() and left.size() >= 12)
	var need := ["spearman", "warrior", "archer", "swordsman", "horseman", "catapult",
		"goblin_spearman", "goblin_rider", "big_goblin", "troll", "pig_boss"]
	var have_all := true
	for k in need:
		if not (k in right) or Building.PRELOAD_SCENES.get(k) == null:
			have_all = false
	verdict("A6 в списке противника все рода людей и гоблинов, сцены есть", have_all)
	var gsid: int = sb.spawn("goblin_spearman", 1, sb.center + Vector3(20.0, 0.0, 0.0), 10, Vector3(-1.0, 0.0, 0.0))
	var hsid0: int = sb.spawn("goblin_spearman", 0, sb.center - Vector3(20.0, 0.0, 0.0), 10, Vector3(1.0, 0.0, 0.0))
	await pframes(5)
	verdict("A7 гоблины справа — красные (сторона красного ИИ), слева — игрока",
		gsid > 0 and int(GameManager.squads[gsid]["faction"]) == Constants.FACTION_ENEMY
		and hsid0 > 0 and int(GameManager.squads[hsid0]["faction"]) == Constants.FACTION_PLAYER)
	sb.clear_all()
	await pframes(10)

	print("═════ B. СЦЕНАРИЙ: КОННИЦА ПРОТИВ ПЕХОТЫ ═════")
	sb.scenario_cav_vs_infantry()
	await pframes(10)
	var riders := 0
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and (u as Unit).stat_id == "goblin_rider" and not (u as Unit).is_dead():
			riders += 1
	verdict("B1 отрядов 4, всадников %d, пехоты %d" % [riders, _alive(F)],
		sb._records.size() == 4 and riders > 0 and _alive(F) > 0)
	# Лимит раскиданных 0 — прорыва нет (прежнее «ударил и встал»)
	sb.set_param("cav_limit", 0.0)
	var runs0: int = Unit.cav_runs
	var lost0: int = await _play(18.0)
	var runs_off: int = Unit.cav_runs - runs0
	verdict("B2 СТАРТ: всадники дошли и ударили — пехота потеряла %d" % lost0, lost0 > 0)

	print("═════ C. ПАНЕЛЬ КАВАЛЕРИИ ═════")
	sb.set_param("cav_range", 22.0)
	var r_ok := true
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and (u as Unit).stat_id == "goblin_rider" and not (u as Unit).is_dead() \
				and absf((u as Unit).charge_range - 22.0) > 0.01:
			r_ok = false
	verdict("C1 ползунок «Разгон» = 22 у каждого живого всадника", r_ok)
	sb.set_param("cav_range", sb._defaults["cav_range"])
	sb.set_param("cav_limit", 3.0)
	runs0 = Unit.cav_runs
	await _play(18.0)
	var runs_on: int = Unit.cav_runs - runs0
	verdict("C2 лимит раскиданных 0 — прорывов нет (%d), лимит 3 — есть (%d), без перезапуска сцены" % [runs_off, runs_on],
		runs_off == 0 and runs_on > 0)
	# Все 12 ползунков обоих родов пишут поля живых бойцов сразу
	var hs: int = sb.spawn("horseman", 0, sb.center - Vector3(40.0, 0.0, 30.0), 6, Vector3(1.0, 0.0, 0.0))
	await pframes(5)
	var live_ok := true
	var bad := ""
	var checks := [["range", "charge_range", 17.0, 1.0], ["trample", "charge_trample_dist", 7.5, 1.0],
		["survive", "charge_survive_frac", 80.0, 0.01], ["push", "charge_push_mult", 4.2, 1.0],
		["through", "charge_run_dist", 13.0, 1.0], ["width", "charge_splash", 3.3, 1.0],
		["hit_cd", "charge_hit_cd", 0.6, 1.0], ["cd", "attack_cooldown", 3.1, 1.0],
		["armor", "armor", 11.0, 1.0], ["knock", "charge_knockback", 4.4, 1.0],
		["limit", "charge_hit_limit", 5.0, 1.0]]
	for ck in sb.CAV_KINDS:
		var pre: String = String(sb.CAV_KINDS[ck])
		for c in checks:
			var pid: String = pre + "_" + String(c[0])
			if not sb._param_by_id.has(pid):
				live_ok = false
				bad += " нет " + pid
				continue
			sb.set_param(pid, float(c[2]))
			for u in get_tree().get_nodes_in_group("all_units"):
				if is_instance_valid(u) and (u as Unit).stat_id == String(ck) and not (u as Unit).is_dead():
					if absf(float((u as Unit).get(String(c[1]))) - float(c[2]) * float(c[3])) > 0.01:
						live_ok = false
						bad += " " + pid
					break
		var hp_id: String = pre + "_hp"
		sb.set_param(hp_id, 777.0)
		for u in get_tree().get_nodes_in_group("all_units"):
			if is_instance_valid(u) and (u as Unit).stat_id == String(ck) and not (u as Unit).is_dead():
				if (u as Unit).max_health < 777.0 - 0.01:
					live_ok = false
					bad += " " + hp_id
				break
	verdict("C2б 12 ползунков × 2 рода: значение у живого бойца в том же кадре%s" % bad, live_ok and hs > 0)
	sb.reset_defaults()
	sb.reset_scene()
	await pframes(5)
	var at_home := true
	for r in sb._records:
		var c: Vector2 = GameManager.squad_centre_xz(int(r["sid"]))
		var p: Vector3 = r["pos"]
		if c == Vector2.INF or Vector2(p.x, p.z).distance_to(c) > 8.0:
			at_home = false
	verdict("C3 СБРОС — все отряды на исходных точках", at_home)

	print("═════ D. СВИНОБОСС ═════")
	sb.clear_all()
	await pframes(10)
	sb.spawn("spearman", 0, sb.center - Vector3(4.0, 0.0, 0.0), 0, Vector3(1.0, 0.0, 0.0))
	var bsid: int = sb.spawn("pig_boss", 1, sb.center + Vector3(30.0, 0.0, 0.0), 1, Vector3(-1.0, 0.0, 0.0))
	await pframes(10)
	sb.set_param("boss_width", 1.0)
	verdict("D1 ползунок ширины полосы пишет BOSS_LANE_CELLS (= %d)" % _GobCfg.BOSS_LANE_CELLS, _GobCfg.BOSS_LANE_CELLS == 1)
	sb.set_param("boss_width", 3.0)
	sb._attacker = 1
	sb.start_fight()
	var boss = null
	for m in GameManager.squads.get(bsid, {}).get("members", []):
		if is_instance_valid(m) and (m as Unit).is_pig_boss():
			boss = m
	var ram_seen := false
	for _i in range(60 * 8):
		await get_tree().physics_frame
		if boss != null and is_instance_valid(boss) and int(boss.ram_phase()) != 0:
			ram_seen = true
			break
	verdict("D2 СТАРТ: Свинобосс пошёл на таран", ram_seen)

	print("═════ E. ПЕХОТА «ВОЛЬНО» ═════")
	sb.clear_all()
	await pframes(10)
	sb.spawn("warrior", 0, sb.center - Vector3(15.0, 0.0, 0.0), 0, Vector3(1.0, 0.0, 0.0))
	sb.spawn("goblin_spearman", 1, sb.center + Vector3(15.0, 0.0, 0.0), 30, Vector3(-1.0, 0.0, 0.0))
	sb._attacker = 0
	sb.set_param("rush_dist", 14.0)
	verdict("E1 ползунок пишет Unit.EASE_RUSH_DIST (= %.1f)" % Unit.EASE_RUSH_DIST, absf(Unit.EASE_RUSH_DIST - 14.0) < 0.01)
	sb.start_fight()
	await pframes(60 * 18)
	var hits := 0
	for u in get_tree().get_nodes_in_group(Constants.unit_group(F)):
		if is_instance_valid(u):
			hits += int((u as Unit).ease_rush_hits)
	verdict("E2 мечники «вольно» врезались рывком: ударов с рывка %d" % hits, hits > 0)

	print("═════ F. СОХРАНИТЬ / ПО УМОЛЧАНИЮ ═════")
	sb.save_tuning()
	verdict("F1 СОХРАНИТЬ КОНФИГ: JSON и строки конфигов записаны",
		FileAccess.file_exists(sb.SAVE_PATH) and FileAccess.file_exists(sb.SNIPPET_PATH))
	sb.reset_defaults()
	verdict("F2 «По умолчанию»: EASE_RUSH_DIST и BOSS_LANE_CELLS вернулись к конфигу",
		absf(Unit.EASE_RUSH_DIST - float(sb._defaults["rush_dist"])) < 0.01
		and _GobCfg.BOSS_LANE_CELLS == int(sb._defaults["boss_width"]))
	await _g_cavalry()
	# Файлы владельца — как были до стенда
	for k in _backup:
		if _backup[k] == null:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(String(k)))
		else:
			var w := FileAccess.open(String(k), FileAccess.WRITE)
			if w != null:
				w.store_string(String(_backup[k]))
				w.close()
	_finish()

func _g_cavalry() -> void:
	print("═════ G. КОННИЦА: НА ЛЕТУ, АВТОСОХРАНЕНИЕ, ПРЕСЕТЫ (ТЗ 16.11.2026) ═════")
	sb.clear_all()
	await pframes(5)
	var sid_h: int = sb.spawn("horseman", sb.SIDE_PLAYER, sb.center + Vector3(-10, 0, 0), 12)
	var sid_g: int = sb.spawn("goblin_rider", sb.SIDE_ENEMY, sb.center + Vector3(25, 0, 0), 12)
	await pframes(5)
	var cav_ids := {"hcav": "horseman", "cav": "goblin_rider"}
	var fields := [["_range", "charge_range", 19.0], ["_through", "charge_run_dist", 7.5],
		["_knock", "charge_knockback", 3.3], ["_limit", "charge_hit_limit", 5.0], ["_hit_cd", "charge_hit_cd", 0.35]]
	var live_ok := true
	var live_txt := ""
	for pre in cav_ids:
		for fd in fields:
			var pid: String = String(pre) + String(fd[0])
			if not sb._param_by_id.has(pid):
				live_ok = false
				live_txt += " нет ползунка %s" % pid
				continue
			sb.set_param(pid, float(fd[2]))
		for u in sb._alive_members(sid_h if pre == "hcav" else sid_g):
			for fd2 in fields:
				if not sb._param_by_id.has(String(pre) + String(fd2[0])):
					continue
				if absf(float((u as Unit).get(String(fd2[1]))) - float(fd2[2])) > 0.01:
					live_ok = false
					live_txt = " %s.%s = %s" % [cav_ids[pre], fd2[1], str((u as Unit).get(String(fd2[1])))]
	verdict("G1 ползунки конницы пишут в живых всадников обеих сторон на лету%s" % live_txt, live_ok)
	# Новый отряд рождается с теми же числами
	var sid_h2: int = sb.spawn("horseman", sb.SIDE_PLAYER, sb.center + Vector3(-10, 0, 14), 6)
	await pframes(3)
	var born_ok: bool = not sb._alive_members(sid_h2).is_empty()
	for u2 in sb._alive_members(sid_h2):
		if absf(float((u2 as Unit).charge_range) - 19.0) > 0.01:
			born_ok = false
	verdict("G2 новый отряд всадников рождается с числами эквалайзера", born_ok)
	# Автосохранение: кнопку никто не жал
	var as0: int = sb.autosaves
	var waited := 0
	while sb.autosaves == as0 and waited < 300:
		await get_tree().process_frame
		waited += 1
	var txt_file: String = FileAccess.get_file_as_string(sb.SAVE_PATH)
	var doc_v: Variant = JSON.parse_string(txt_file)
	var auto_ok: bool = sb.autosaves > as0 and typeof(doc_v) == TYPE_DICTIONARY \
		and absf(float(((doc_v as Dictionary)["values"] as Dictionary).get("hcav_range", 0.0)) - 19.0) < 0.01 \
		and absf(float(((doc_v as Dictionary)["values"] as Dictionary).get("cav_knock", 0.0)) - 3.3) < 0.01
	verdict("G3 правка ползунка сама легла в файл (без кнопки), кадров ожидания %d" % waited, auto_ok)
	# Пресет: сохранить, сбросить, загрузить
	var pname := "qa_cav_probe"
	var p_ok: bool = sb.save_preset(pname)
	sb.reset_defaults()
	var back_def: bool = absf(sb.get_param("hcav_range") - float(sb._defaults["hcav_range"])) < 0.01
	var l_ok: bool = sb.load_preset(pname)
	var pres_ok := p_ok and back_def and l_ok
	for pre2 in cav_ids:
		for fd3 in fields:
			var pid2: String = String(pre2) + String(fd3[0])
			if sb._param_by_id.has(pid2) and absf(sb.get_param(pid2) - float(fd3[2])) > 0.01:
				pres_ok = false
	for u3 in sb._alive_members(sid_h):
		if absf(float((u3 as Unit).charge_range) - 19.0) > 0.01:
			pres_ok = false
	verdict("G4 пресет: сохранён, после сброса загружен — числа и живые всадники те же (запись %s сброс %s загрузка %s)" % [p_ok, back_def, l_ok], pres_ok)
	# Перезапуск песочницы: числа читаются из файла
	sb.save_tuning(true)
	var runup_was: float = sb._cav_get("horseman", "charge_min_runup")
	main.get_parent().remove_child(main)
	main.queue_free()
	await pframes(5)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	sb = main.get("dev_sandbox")
	var re_ok: bool = sb != null
	if re_ok:
		for pre3 in cav_ids:
			for fd4 in fields:
				var pid3: String = String(pre3) + String(fd4[0])
				if sb._param_by_id.has(pid3) and absf(sb.get_param(pid3) - float(fd4[2])) > 0.01:
					re_ok = false
		re_ok = re_ok and absf(sb._cav_get("horseman", "charge_min_runup") - runup_was) < 0.01
		var sid_h3: int = sb.spawn("horseman", sb.SIDE_PLAYER, sb.center, 6)
		await pframes(3)
		for u4 in sb._alive_members(sid_h3):
			if absf(float((u4 as Unit).charge_range) - 19.0) > 0.01 or absf(float((u4 as Unit).charge_knockback) - 3.3) > 0.01:
				re_ok = false
	verdict("G5 новый вход в песочницу: числа конницы прочитаны из файла и стоят у всадников", re_ok)
	if sb != null:
		sb.autosave = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://sandbox_presets/%s.json" % pname))
	await _block_h()

## ── H. ТЗ 18.11.2026: умолчания, кнопки, свободное управление, кирпич ───────
func _block_h() -> void:
	print("═════ H. ТЗ 18.11.2026: ПЕСОЧНИЦА ПРИ СТАРТЕ ═════")
	if sb == null:
		verdict("H0 песочница поднята", false)
		return
	sb.clear_all()
	await pframes(5)
	var att := sb._layer.find_child("AttackerOption", true, false) as OptionButton
	verdict("H1 при входе: «Атакует игрок», стоящие — «Вольно»",
		sb._attacker == sb.SIDE_PLAYER and sb._defender_stance == "attack" and att != null and att.selected == 0)
	var texts: Array = []
	for b in sb._layer.find_children("*", "Button", true, false):
		texts.append((b as Button).text)
	var no_army := true
	for t in texts:
		if String(t).find("×20") >= 0 or String(t).find("Управлять противником") >= 0:
			no_army = false
	verdict("H2 кнопок «Армия ×20» и тумблера «Управлять противником» нет", no_army
		and sb._layer.find_child("CtlEnemy", true, false) == null)
	sb.scenario_forest_gap()
	await pframes(5)
	var men := 0
	for u in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u) and not (u as Unit).is_dead():
			men += 1
	verdict("H3 «Лесная щель»: посажено %d стволов, бойцов на карте %d" % [sb.gap_planted, men],
		sb.gap_planted > 0 and men == 0)
	sb.clear_all()
	await pframes(5)
	# Кирпич: 30 всадников — цельный прямоугольник
	var hs: int = sb.spawn("horseman", sb.SIDE_PLAYER, sb.center - Vector3(12.0, 0.0, 0.0), 30, Vector3(1.0, 0.0, 0.0))
	var es: int = sb.spawn("spearman", sb.SIDE_ENEMY, sb.center + Vector3(12.0, 0.0, 0.0), 30, Vector3(-1.0, 0.0, 0.0))
	await pframes(5)
	var rows := {}
	for u2 in sb._alive_members(hs):
		var k: int = int(round(((u2 as Unit).global_position.x - sb.center.x) * 10.0))
		rows[k] = int(rows.get(k, 0)) + 1
	var sizes: Array = rows.values()
	sizes.sort()
	verdict("H4 кирпич: 30 всадников — ряды %s (все равны)" % str(sizes),
		sizes.size() >= 2 and int(sizes[0]) == int(sizes[sizes.size() - 1]))
	var SF = load("res://scripts/units/SquadFormation.gd")
	verdict("H4б brick_cols: 30/8 → %d, 30/10 → %d, 29/8 → %d, 28/8 → %d, 7/3 → %d" % [SF.brick_cols(30, 8),
		SF.brick_cols(30, 10), SF.brick_cols(29, 8), SF.brick_cols(28, 8), SF.brick_cols(7, 3)],
		SF.brick_cols(30, 8) == 6 and SF.brick_cols(30, 10) == 10 and SF.brick_cols(29, 8) == 8
		and SF.brick_cols(28, 8) == 7 and SF.brick_cols(7, 3) == 3)
	# Свободное управление: выделение переключает сторону, приказ уходит ей
	var sm = main.selection_manager
	var e0: Unit = sb._alive_members(es)[0]
	var h0: Unit = sb._alive_members(hs)[0]
	sm._free_switch(e0.faction)
	sm._select(e0)
	var sel_e: int = sm.selected_units.size()
	verdict("H5 свободное управление включено; отряд противника выделен обычным выделением (%d бойцов, сторона %d)" % [sel_e, sm.ctl_fac],
		sm.free_control and sel_e >= 30 and sm.ctl_fac == e0.faction)
	sm._free_switch(h0.faction)
	verdict("H5б клик по своей стороне возвращает управление игроку, выделение противника снято",
		sm.ctl_fac == Constants.FACTION_PLAYER and sm.selected_units.is_empty())
	# Фаланга с порога: копейщики в «Защите» — копья опущены
	sb._set_stance_squad(es, "defense")
	await pframes(40)
	var down := 0
	for u3 in sb._alive_members(es):
		if (u3 as Unit).has_method("_spear_leveled") and (u3 as Unit)._spear_leveled():
			down += 1
	verdict("H6 «Фаланга» изучена с порога: в «Защите» копья опущены у %d из 30" % down,
		GameManager.spear_wall_ready(es) and down >= 10)
	# Кнопки «СОХРАНИТЬ» и «КОНФИГ»
	var sv := sb._layer.find_child("SaveButton", true, false) as Button
	var cf := sb._layer.find_child("ConfigButton", true, false) as Button
	sb.set_param("hcav_range", 9.0)
	sb.apply_now()
	var ok_r := true
	for u4 in sb._alive_members(hs):
		if absf(float((u4 as Unit).charge_range) - 9.0) > 0.01:
			ok_r = false
	verdict("H7 «СОХРАНИТЬ» (жёлтая): числа у живых всадников без перезапуска боя", sv != null and ok_r and sb.applies == 1)
	var GT = load("res://scripts/GameTuning.gd")
	var had: Variant = FileAccess.get_file_as_string(GT.PATH) if FileAccess.file_exists(GT.PATH) else null
	var wrote: bool = sb.save_global()
	var n_apply: int = GT.load_and_apply(true)
	var probe := {"charge_range": 0.0}
	var fake: Unit = Building.PRELOAD_SCENES.get("horseman").instantiate()
	fake._apply_config_stats("horseman")
	var glob_ok: bool = absf(float(fake.charge_range) - 9.0) < 0.01
	fake.free()
	verdict("H8 «КОНФИГ»: файл настроек игры записан, новая партия читает его (записей %d, разгон нового всадника 9 м: %s)" % [n_apply, glob_ok],
		cf != null and wrote and n_apply > 0 and glob_ok)
	if had == null:
		GT.remove_file()
	else:
		var fw := FileAccess.open(GT.PATH, FileAccess.WRITE)
		fw.store_string(String(had))
		fw.close()
		GT.load_and_apply(false)
	sb.set_param("hcav_range", 6.0)
	# Шок 6 с и подсказка у белого «!»
	var Opt = load("res://scripts/perf_config.gd")
	var mk = GameManager.state_markers() if GameManager.has_method("state_markers") else null
	verdict("H9 шок сбитого конём — %.1f с; подсказка «%s»" % [Opt.shock_stun_sec, mk.TIP_SHOCK_CAV if mk != null else "?"],
		absf(Opt.shock_stun_sec - 6.0) < 0.01 and mk != null and String(mk.TIP_SHOCK_CAV) == "Ошеломлены ударом конницы")
	sb.clear_all()
