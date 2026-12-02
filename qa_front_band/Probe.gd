extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД ЭТАПА 0 «ЛЕНТА ФРОНТА» (проект 27.11.2026): СВАЛКА У РЕКИ
## ═══════════════════════════════════════════════════════════════════════════
## Сцена владельца (скриншоты 173157-180141): копейщики игрока спиной к реке,
## на них давит орда — гоблины-копейщики и свиноконница, глубокой массой.
## Раз в 5 с печатает: честный тик армии и его этапы (окна через одно — без
## часов на бойцах), долю контакта, глубину слоя «атакующих», плотность
## (своих соседей ближе 0.8 м), пояса ленты (удар / подпор / резерв) и цену
## GDScript-тика бойцов ПО ПОЯСАМ (окна с tag_meter).
## Итог: какую долю тика дают подпор+резерв и пары плотности — ворота Этапа 0
## (меньше 30 % — проект пересматривается до кода).
##   godot --headless --path . res://qa_front_band/Probe.tscn -- nowait=1 [mul=2.6] [sec=70] [z=…] [river=1]
## Вердиктов нет — измеритель.

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const WIN_SEC := 5.0
const ALLY_R := 0.8

var main = null
var _mul := 1.0
var _sec := 70.0
var _z := INF
var _river := true
var _shot := ""            # оконный снимок каждого окна: путь без .png
var _camh := 46.0
var _gob := 1.0            # множитель численности орды (1 — перевес ×2.5)
var _forest_hits := 0
var _spawned := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("mul="): _mul = float(s.substr(4))
		if s.begins_with("sec="): _sec = float(s.substr(4))
		if s.begins_with("z="): _z = float(s.substr(2))
		if s.begins_with("river="): _river = int(s.substr(6)) != 0
		if s.begins_with("gob="): _gob = float(s.substr(4))
		if s.begins_with("shot="): _shot = s.substr(5)
		if s.begins_with("camh="): _camh = float(s.substr(5))
	call_deferred("_run")
	var dog := Timer.new()
	dog.wait_time = 840.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 840 с")
		get_tree().quit())
	add_child(dog)
	dog.start()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

## Блок cols×rows с шагом gap; фронт — course. Разметка — как у песочницы
func _block(kind: String, fac: int, at: Vector3, cols: int, rows: int, gap: float, course: Vector3) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	var side := Vector3(course.z, 0.0, -course.x)
	var slots: Array = []
	var men: Array = []
	for i in range(cols * rows):
		var col: int = i % cols
		var row: int = i / cols
		var p := at + side * ((float(col) - float(cols - 1) * 0.5) * gap) - course * (float(row) * gap)
		if not GameManager.is_passable(p.x, p.z):
			_forest_hits += 1
			var np: Vector2 = GameManager.nearest_passable(p.x, p.z, main.MAP_CLAMP_X, main.MAP_CLAMP_Z)
			if np.is_finite():
				p = Vector3(np.x, 0.0, np.y)
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = fac
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		u._facing = course
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
		men.append(u)
		_spawned += 1
	GameManager.squad_set_formation(sid, slots, course, false)
	if kind == "goblin_rider":
		for u2 in men:
			(u2 as Unit).set_stance("attack")
		GameManager.on_squad_stance(sid, "attack")
	return sid

func _alive(fac: int) -> int:
	var n := 0
	for u in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead() and (u as Unit).tick_on:
			n += 1
	return n

func _nearest(sid: int, foes: Array) -> int:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	var best := 0
	var bd := 1e18
	for f in foes:
		var c2: Vector2 = GameManager.squad_centre_xz(int(f))
		if c2 == Vector2.INF:
			continue
		var d: float = c.distance_squared_to(c2)
		if d < bd:
			bd = d
			best = int(f)
	return best

func _run() -> void:
	Engine.max_fps = 0
	_Opt.horde_edge_entry = false
	# Чистая карта песочницы (ни построек, ни бойцов, ни леса; ИИ стоят) — та
	# же, на которой сняты скриншоты владельца; действуют его числа песочницы
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for nm in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd", "boss_commander",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.pop_limit_enabled = false
	var left := 0
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			left += 1
	print("  песочница: %s; живых на карте до расстановки: %d" % [str(main.get("sandbox")), left])
	await pframes(10)
	var ford: Vector3 = main.ford_point()
	var z0: float = _z if _z != INF else ford.z - 60.0
	var rx: float = main.river_x(z0)
	var bank: float = float(main.RIVER_HALF_W) + float(main.RIVER_BANK)
	# Игрок — на западном берегу спиной к воде, фронт на запад; орда — западнее
	var face_p := Vector3(-1.0, 0.0, 0.0)
	var face_g := Vector3(1.0, 0.0, 0.0)
	var px: float = rx - bank - (12.0 if _river else 80.0)
	var per_line: int = maxi(int(round(8.0 * sqrt(_mul))), 4)
	var n_spear: int = int(round(10.0 * _mul))
	var n_sword: int = int(round(4.0 * _mul))
	var n_arch: int = int(round(2.0 * _mul))
	var n_gob: int = int(round(36.0 * _mul * _gob))
	var n_rid: int = int(round(8.0 * _mul * _gob))
	var ps: Array = []
	var gs: Array = []
	var step_z := 10.0
	var idx := 0
	for k in range(n_spear + n_sword + n_arch):
		var kind: String = "spearman" if k < n_spear else ("warrior" if k < n_spear + n_sword else "archer")
		var line: int = idx / per_line
		var col: int = idx % per_line
		var at := Vector3(px + float(line) * 3.6, 0.0, z0 + (float(col) - float(per_line - 1) * 0.5) * step_z)
		ps.append(_block(kind, P, at, 15, 2, 0.6, face_p))
		idx += 1
	idx = 0
	var gx: float = px - 34.0
	for k in range(n_gob + n_rid):
		var kind2: String = "goblin_rider" if k < n_rid else "goblin_spearman"
		var line2: int = idx / per_line
		var col2: int = idx % per_line
		var at2 := Vector3(gx - float(line2) * 4.2, 0.0, z0 + (float(col2) - float(per_line - 1) * 0.5) * step_z)
		if kind2 == "goblin_rider":
			gs.append(_block(kind2, G, at2, 6, 2, 1.5, face_g))
		else:
			gs.append(_block(kind2, G, at2, 10, 3, 0.8, face_g))
		idx += 1
	await pframes(20)
	print("═════ ЗОНД «ЛЕНТА ФРОНТА», этап 0: mul=%.2f, у реки=%s, z=%.0f, ось русла x=%.1f ═════" % [_mul, str(_river), z0, rx])
	print("  игрок: %d отрядов (копья %d, мечи %d, лучники %d); орда: %d отрядов (кабаны %d, копейщики %d); всего бойцов %d; точек вне проходимого при расстановке %d" % [
		ps.size(), n_spear, n_sword, n_arch, gs.size(), n_rid, n_gob, _spawned, _forest_hits])
	# Орда — в атаку отрядами на ближайший чужой отряд (как СТАРТ песочницы)
	for g in gs:
		var t: int = _nearest(int(g), ps)
		if t > 0:
			GameManager.squad_attack_squad(int(g), t, true)
	_Opt.front_band = true
	_Opt.frame_watch = true
	_Opt.sys_meter = true
	_Opt.tick_meter = true
	var army = GameManager.army
	var t0: float = Unit.game_sec
	var win := 0
	# Сводка по окнам контакта
	var s_tick := 0.0; var s_tick_n := 0
	var s_stage: Dictionary = {}
	var s_band_us := [0.0, 0.0, 0.0, 0.0]
	var s_band_fr := 0
	var s_pairs := [0.0, 0.0, 0.0, 0.0]
	var s_rows := [0.0, 0.0, 0.0, 0.0]
	var s_probe_n := 0
	var s_atk := 0.0; var s_hit := 0.0; var s_alive := 0.0
	var s_atk_band := [0.0, 0.0, 0.0, 0.0]
	var s_hist := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	while Unit.game_sec - t0 < _sec:
		var tags: bool = (win % 2) == 1
		_Opt.tag_meter = tags
		_Opt.sys_reset(); _Opt.tick_reset(); _Opt.band_reset()
		army.front_stat_reset()
		var fr := 0
		var w0: float = Unit.game_sec
		while Unit.game_sec - w0 < WIN_SEC:
			await get_tree().physics_frame
			fr += 1
		var tick: float = _Opt.tick_ms()
		var fw: Dictionary = _Opt.fw_totals()
		var parts := PackedStringArray()
		var stage_ms: Dictionary = {}
		for k in fw:
			if String(k).begins_with("тик:"):
				var ms: float = float(int(fw[k])) / 1000.0 / float(maxi(fr, 1))
				stage_ms[String(k)] = ms
				parts.append("%s %.2f" % [String(k).trim_prefix("тик:").get_slice("(", 0), ms])
		var pr: PackedFloat32Array = army.contact_probe(ALLY_R, Unit.State.ATTACKING, 14.0)
		var st: PackedFloat32Array = army.front_stat()
		var alive: float = maxf(pr[0], 1.0)
		var atk: float = maxf(pr[1], 1.0)
		if _shot != "":
			_Opt.front_band_debug = true
			var cam = main.get("_camera")
			if cam != null:
				cam.set_process(false)
				cam.min_height = 5.0
				cam.max_height = 200.0
				cam.jump_to(Vector3(px - 14.0, 0.0, z0), _camh)
			await get_tree().process_frame
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("%s_t%02d.png" % [_shot, int(Unit.game_sec - t0)])
		print("\n── окно %d (%s), t=%.0f с: живых игрок %d / орда %d ──" % [win, "часы на бойцах: пояса" if tags else "честное", Unit.game_sec - t0, _alive(P), _alive(G)])
		print("  тик армии %.2f мс/кадр (%d физкадров); этапы: %s" % [tick, fr, "; ".join(parts)])
		# Ленты по виду: свой фронт / окружён (весь отряд — удар) / резерв цепочкой
		var fl := [[0, 0, 0], [0, 0, 0], [0, 0, 0]]
		var men_fl := [[0, 0, 0], [0, 0, 0], [0, 0, 0]]
		var rc: PackedFloat32Array = GameManager.front_recs
		var q := 0
		while q + 14 < rc.size():
			var fc: int = clampi(int(rc[q + 1]), 0, 2)
			var fg: int = clampi(int(rc[q + 11]), 0, 2)
			fl[fc][fg] += 1
			men_fl[fc][fg] += int(rc[q + 8] + rc[q + 9] + rc[q + 10])
			q += 15
		print("  ленты (свой фронт / окружён / резерв цепочкой), отрядов [бойцов]: игрок %d/%d/%d [%d/%d/%d]; орда %d/%d/%d [%d/%d/%d]" % [
			fl[0][0], fl[0][1], fl[0][2], men_fl[0][0], men_fl[0][1], men_fl[0][2],
			fl[2][0], fl[2][1], fl[2][2], men_fl[2][0], men_fl[2][1], men_fl[2][2]])
		print("  лент %d; пояса строк: удар %d, подпор %d, резерв %d, вне ленты %d; расчёт фронта %.0f мкс за цикл (%d циклов), худший кадр %.0f мкс" % [
			int(st[0]), int(st[1]), int(st[2]), int(st[3]), int(st[4]), st[5] / maxf(st[6], 1.0), int(st[6]), st[7]])
		print("  в атаке %d (%.0f %% живых); чужой в досягаемости тел у %d (%.0f %% живых, %.0f %% атакующих)" % [
			int(pr[1]), 100.0 * pr[1] / alive, int(pr[2]), 100.0 * pr[2] / alive, 100.0 * pr[2] / atk])
		print("  атакующие по дистанции до ближайшего чужого: <1.5 м %.0f %%, 1.5-3 %.0f %%, 3-5 %.0f %%, 5-8 %.0f %%, 8-12 %.0f %%, дальше %.0f %%" % [
			100.0 * pr[6] / atk, 100.0 * pr[7] / atk, 100.0 * pr[8] / atk, 100.0 * pr[9] / atk, 100.0 * pr[10] / atk, 100.0 * pr[11] / atk])
		print("  атакующие по поясам: удар %.0f %%, подпор %.0f %%, резерв %.0f %%, вне ленты %.0f %%" % [
			100.0 * pr[13] / atk, 100.0 * pr[14] / atk, 100.0 * pr[15] / atk, 100.0 * pr[12] / atk])
		var pt: float = maxf(pr[3], 1.0)
		print("  плотность: своих ближе %.1f м в среднем %.2f (у атакующих %.2f), строк с ≥ 4 соседями %.0f %%; по поясам соседей/строку: удар %.2f, подпор %.2f, резерв %.2f, вне %.2f; доля пар: удар %.0f %%, подпор %.0f %%, резерв %.0f %%, вне %.0f %%" % [
			ALLY_R, pr[3] / alive, pr[4] / atk, 100.0 * pr[5] / alive,
			pr[21] / maxf(pr[17], 1.0), pr[22] / maxf(pr[18], 1.0), pr[23] / maxf(pr[19], 1.0), pr[20] / maxf(pr[16], 1.0),
			100.0 * pr[21] / pt, 100.0 * pr[22] / pt, 100.0 * pr[23] / pt, 100.0 * pr[20] / pt])
		var in_contact: bool = pr[2] >= 0.03 * alive
		if tags:
			var bu: PackedInt64Array = _Opt._band_us
			var bn: PackedInt64Array = _Opt._band_n
			var tot: float = maxf(float(bu[0] + bu[1] + bu[2] + bu[3]), 1.0)
			print("  GDScript-тик бойцов по поясам, мс/кадр (тиков): удар %.2f (%d), подпор %.2f (%d), резерв %.2f (%d), вне ленты %.2f (%d); доли: %.0f / %.0f / %.0f / %.0f %%" % [
				float(bu[1]) / 1000.0 / fr, bn[1], float(bu[2]) / 1000.0 / fr, bn[2], float(bu[3]) / 1000.0 / fr, bn[3], float(bu[0]) / 1000.0 / fr, bn[0],
				100.0 * bu[1] / tot, 100.0 * bu[2] / tot, 100.0 * bu[3] / tot, 100.0 * bu[0] / tot])
			if in_contact:
				for b in range(4):
					s_band_us[b] += float(bu[b]) / 1000.0
				s_band_fr += fr
		elif in_contact:
			s_tick += tick; s_tick_n += 1
			for k2 in stage_ms:
				s_stage[k2] = float(s_stage.get(k2, 0.0)) + float(stage_ms[k2])
		if in_contact:
			s_probe_n += 1
			s_alive += pr[0]; s_atk += pr[1]; s_hit += pr[2]
			for b2 in range(4):
				s_pairs[b2] += pr[20 + b2]
				s_rows[b2] += pr[16 + b2]
				s_atk_band[b2] += pr[12 + b2]
			for h in range(6):
				s_hist[h] += pr[6 + h]
		win += 1
	_Opt.tag_meter = false
	# ── ИТОГ ────────────────────────────────────────────────────────────────
	print("\n═════ ИТОГ ЭТАПА 0 (окна с контактом ≥ 3 %% живых) ═════")
	if s_tick_n == 0 or s_band_fr == 0 or s_probe_n == 0:
		print("  контакта не было — сцена не сошлась, итог не считается")
		get_tree().quit()
		return
	var tick_avg: float = s_tick / float(s_tick_n)
	var stage_units := 0.0
	var stage_core := 0.0
	for k3 in s_stage:
		var v: float = float(s_stage[k3]) / float(s_tick_n)
		print("  этап «%s»: %.2f мс/кадр" % [String(k3).trim_prefix("тик:"), v])
		if String(k3).contains("бойцы"): stage_units = v
		if String(k3).contains("ядро"): stage_core = v
	var bt: float = maxf(s_band_us[0] + s_band_us[1] + s_band_us[2] + s_band_us[3], 0.001)
	var sh_strike: float = s_band_us[1] / bt
	var sh_sup: float = s_band_us[2] / bt
	var sh_res: float = s_band_us[3] / bt
	var sh_out: float = s_band_us[0] / bt
	var ptot: float = maxf(s_pairs[0] + s_pairs[1] + s_pairs[2] + s_pairs[3], 1.0)
	print("  честный тик армии: %.2f мс/кадр; живых в среднем %.0f" % [tick_avg, s_alive / s_probe_n])
	print("  в атаке %.0f %% живых; чужой у тела у %.0f %% живых; атакующие дальше 3 м от чужого: %.0f %%" % [
		100.0 * s_atk / maxf(s_alive, 1.0), 100.0 * s_hit / maxf(s_alive, 1.0),
		100.0 * (s_hist[2] + s_hist[3] + s_hist[4] + s_hist[5]) / maxf(s_atk, 1.0)])
	print("  строк по поясам: удар %.0f %%, подпор %.0f %%, резерв %.0f %%, вне ленты %.0f %%" % [
		100.0 * s_rows[1] / maxf(s_alive, 1.0), 100.0 * s_rows[2] / maxf(s_alive, 1.0), 100.0 * s_rows[3] / maxf(s_alive, 1.0), 100.0 * s_rows[0] / maxf(s_alive, 1.0)])
	print("  GDScript-тик бойцов по поясам: удар %.0f %%, подпор %.0f %%, резерв %.0f %%, вне ленты %.0f %%" % [
		100.0 * sh_strike, 100.0 * sh_sup, 100.0 * sh_res, 100.0 * sh_out])
	print("  пары плотности (свои ближе %.1f м) по поясам: удар %.0f %%, подпор %.0f %%, резерв %.0f %%, вне ленты %.0f %%" % [
		ALLY_R, 100.0 * s_pairs[1] / ptot, 100.0 * s_pairs[2] / ptot, 100.0 * s_pairs[3] / ptot, 100.0 * s_pairs[0] / ptot])
	var cut_units: float = stage_units * (sh_sup + sh_res)
	var cut_core_hi: float = stage_core * (s_pairs[2] + s_pairs[3]) / ptot
	print("  ПОТОЛОК этапа 2 (подпор и резерв без GDScript-тика): %.2f мс = %.0f %% тика" % [cut_units, 100.0 * cut_units / maxf(tick_avg, 0.001)])
	print("  ПОТОЛОК этапа 4 (пары подпора и резерва в шаге/разведении ядра; верхняя оценка — этап ядра делится по доле пар): %.2f мс = %.0f %% тика" % [
		cut_core_hi, 100.0 * cut_core_hi / maxf(tick_avg, 0.001)])
	var sum_cut: float = cut_units + cut_core_hi
	print("  удержание (этап 2, ручка front_band_hold=%s): удержаний резерва %d, шагов следом за фронтом %d, ожиданий линии передними %d" % [str(_Opt.front_band_hold), Unit.fb_holds, Unit.fb_follows, Unit.fb_leads])
	print("  ВОРОТА ЭТАПА 0 (плотность и контакт ≥ 30 %% тика): %.2f мс из %.2f = %.0f %% — %s" % [
		sum_cut, tick_avg, 100.0 * sum_cut / maxf(tick_avg, 0.001),
		"ПРОЙДЕНЫ" if sum_cut >= 0.3 * tick_avg else "НЕ ПРОЙДЕНЫ"])
	get_tree().quit()
