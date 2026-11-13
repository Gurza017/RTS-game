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
