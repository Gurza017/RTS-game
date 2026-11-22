extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: НАТИСК КОННИЦЫ В СТРОЙ ПЕХОТЫ (ТЗ 11.11.2026, «чардж кавалерии»)
## ═══════════════════════════════════════════════════════════════════════════
## 30 всадников на полном скаку врезаются в живой строй пехоты. Раз в полсекунды
## печатается: сколько всадников живо, чем заняты (покой / ход / бой), сколько
## в разгоне, сколько достают цель, сколько ударов нанесено за окно, глубина
## проникновения (мин / медиана / макс по оси удара от переднего края чужого
## строя), растяжка отряда, паникующие, живые враги и снос их строя.
## В конце — вердикты: прорыв, непрерывность боя, целостность отряда, паника.
##
## Запуск: godot --headless --path . res://qa_cav_charge/Probe.tscn
##   -- cav=horseman|goblin_rider foe=warrior|archer|spearman|goblin_spearman
##      n=30 foes=90 rows=6 sec=40 hp=1.0 (множитель запаса врага)

const _Opt := preload("res://scripts/perf_config.gd")
const _UStats := preload("res://scripts/unit_stats_config.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)
var _args: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	var t := get_tree().create_timer(500.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 500 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_cav_charge: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

## Отряд: фронт к dir_x по оси X, ряды уходят назад
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, dir_x: float,
		hp_mult: float = 1.0) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		if hp_mult != 1.0:
			u.max_health *= hp_mult
			u.current_health = u.max_health
		GameManager.add_to_squad(sid, u)
		_mine[u.get_instance_id()] = true
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	var out: Array = []
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

## Чужие сцене (дикие, охрана, рабочие) — вон со всей карты: гноллы и тролли
## вмешиваются в замер (ловушка «дикие»)
var _mine: Dictionary = {}
func _purge_wild(_around: Vector3, _r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or _mine.has(u.get_instance_id()):
			continue
		u.take_damage(1e12)

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	main._clear_area_of_resources(_site, 80.0)
	_purge_wild(_site, 120.0)
	await pframes(3)

	if _args.has("scene"):
		await _run_scene()
		return
	var cav_kind: String = String(_args.get("cav", "horseman"))
	var foe_kind: String = String(_args.get("foe", "warrior"))
	var n_cav: int = int(_args.get("n", "30"))
	var n_foe: int = int(_args.get("foes", "90"))
	var rows: int = int(_args.get("rows", "6"))
	var sec: float = float(_args.get("sec", "22"))
	var hp_mult: float = float(_args.get("hp", "1.0"))
	var cav_fac: int = Constants.FACTION_PLAYER
	var foe_fac: int = Constants.FACTION_ENEMY
	if cav_kind == "goblin_rider":
		cav_fac = Constants.FACTION_GOBLIN
		foe_fac = Constants.FACTION_PLAYER
	if foe_kind == "goblin_spearman":
		foe_fac = Constants.FACTION_GOBLIN
	# Тяжёлые цели (ТЗ 13.11.2026, вечер): туша, тролль, Свинобосс — орда людям,
	# красные кабанам (свои своих не бьют)
	var heavy_foe: bool = foe_kind in ["big_goblin", "troll", "pig_boss"]
	if heavy_foe and cav_fac != Constants.FACTION_GOBLIN:
		foe_fac = Constants.FACTION_GOBLIN

	# Враг: фронт к −X, передний ряд на x0, ряды уходят в +X
	var x0: float = _site.x
	var fr: Array = _squad(foe_kind, foe_fac, _site, n_foe, maxi(n_foe / rows, 1),
		2.2 if heavy_foe else 0.6, -1.0, hp_mult)
	var foe_sid: int = fr[0]
	var foes: Array = fr[1]
	# Второй отряд ЗА первым (`back=archer`): живой щит — таран по переднему
	# отряду не должен ни ранить, ни раскидывать задний (ТЗ 16.11.2026, п. 2)
	var back_kind: String = String(_args.get("back", ""))
	var backs: Array = []
	var back_touched: Dictionary = {}
	var back_hp0: float = 0.0
	if back_kind != "":
		var depth: float = float(rows) * 0.6
		var br: Array = _squad(back_kind, foe_fac, _site + Vector3(depth + float(_args.get("bgap", "1.2")), 0.0, 0.0),
			60, 20, 0.6, -1.0)
		backs = br[1]
		for b0 in backs:
			back_hp0 += (b0 as Unit).current_health
	# Тролль без логова усыновляет пень партии и уходит к нему — держим на месте
	for fu in foes:
		if (fu as Unit).get("ford_hold") != null:
			(fu as Unit).set("ford_hold", (fu as Unit).global_position)
	# Конница: в 45 м, фронт к +X, два ряда
	var cgap: float = 0.55 * _UStats.formation_spacing_mult(cav_kind)
	var cr: Array = _squad(cav_kind, cav_fac, _site + Vector3(-float(_args.get("dist", "45")), 0.0, 0.0), n_cav, maxi(n_cav / 2, 1), cgap, 1.0)
	var cav_sid: int = cr[0]
	var cav: Array = cr[1]
	# ── Копья (ТЗ 16.11.2026, письмо 11): `face=front|flank|rear` — куда смотрит
	# строй врага относительно удара (разметка с курсом + взгляд), `fstance=defense`,
	# `fmove=1` — враг идёт колонной поперёк удара, `forge=id,id` — кузница врага
	var face: String = String(_args.get("face", ""))
	for fid in String(_args.get("forge", "")).split(",", false):
		GameManager.finish_research(foe_fac, fid)
	if face != "":
		var fdir := Vector3(-1, 0, 0)
		if face == "flank":
			fdir = Vector3(0, 0, 1)
		elif face == "rear":
			fdir = Vector3(1, 0, 0)
		var slots: Array = []
		for fu2 in foes:
			slots.append((fu2 as Unit).global_position)
			(fu2 as Unit)._facing = fdir
		GameManager.squad_set_formation(foe_sid, slots, fdir, false)
	if _args.has("fstance"):
		for fu3 in foes:
			(fu3 as Unit).set_stance(String(_args["fstance"]))
	await pframes(5)
	if String(_args.get("fmove", "0")) == "1":
		for fu4 in foes:
			(fu4 as Unit).command_move((fu4 as Unit).global_position + Vector3(0, 0, 80))
	print("\n═════ %d × %s → %d × %s (%d рядов, запас ×%.1f), %.0f с ═════" % [
		n_cav, cav_kind, n_foe, foe_kind, rows, hp_mult, sec])
	# Приказ — как ПКМ игрока: цель одна на отряд, замок приказа
	for m0 in cav:
		(m0 as Unit).command_attack(foes[n_foe / rows / 2], true, true, true)
	# Враг видит конницу и встаёт к ней лицом (иначе сектор удара — «фланг»
	# по случайному взгляду, и строй выкашивает долями запаса за секунду)
	if String(_args.get("foe_order", "1")) == "1":
		GameManager.squad_attack_squad(foe_sid, cav_sid, true)
	var foe_depth: float = float(rows - 1) * 0.6
	var foe_x_start: float = _median_x(foes)

	var t_contact: float = -1.0
	# Письмо 13: выход из свалки по приказу хода (escape=T с от контакта) и «кулак»
	var esc_t: float = float(_args.get("escape", "0"))
	var esc_f: int = -1
	var esc_n: int = 0
	var w_start: float = _width_z(cav)
	var w_contact: float = -1.0
	var foe_curve: Array = []
	var back_loss: float = 0.0
	var foe_half: int = -1
	var at3: Array = []
	var strikes_prev: int = 0
	var impacts0: int = Unit.cav_impacts_dealt
	var max_panic: int = 0
	var idle_samples: int = 0      # выборок «всадник без дела рядом с врагом»
	var samples: int = 0
	var fight_samples: int = 0     # выборок после контакта
	var active_sum: float = 0.0    # доля всадников, занятых боем/движением к врагу
	var last_strike: Dictionary = {}   # id → [счётчик ударов, время последнего]
	var stale_max: int = 0
	var max_spread: float = 0.0
	var deepest_med: float = -INF
	var foe_alive_at_contact: int = n_foe
	var foe_x_contact: float = INF     # медиана чужого строя в миг контакта
	var foe_push: float = 0.0          # на сколько его сдвинуло по ходу удара за 5 с
	var max_x: Dictionary = {}         # id всадника → самая дальняя точка по ходу
	var frames: int = int(sec * 60.0)
	for f in range(frames):
		await get_tree().physics_frame
		if f % 120 == 0:
			_purge_wild(_site, 0.0)
		if t_contact >= 0.0 and w_contact < 0.0:
			w_contact = _width_z(cav)
		if esc_t > 0.0 and esc_f < 0 and t_contact >= 0.0 and float(f) / 60.0 - t_contact >= esc_t:
			esc_f = f
			var ea: Array = _alive(cav)
			esc_n = ea.size()
			for eu in ea:
				var ep: Vector3 = (eu as Unit).global_position
				(eu as Unit).command_move(Vector3(_site.x - 40.0, 0.0, ep.z), false, Vector3.ZERO, false, true)
			print("   [выход] приказ хода назад через строй: всадников %d, медиана x %.1f (строй врага x %.1f)" % [esc_n, _median_x(ea) - _site.x, _median_x(_alive(foes)) - _site.x])
		if esc_f >= 0 and (f - esc_f) % 120 == 0 and f > esc_f and f - esc_f <= 600:
			var out := 0
			var ea2: Array = _alive(cav)
			for eu2 in ea2:
				if (eu2 as Unit).global_position.x < _site.x - 12.0:
					out += 1
			print("   [выход] +%d с: выехало %d из %d (живых %d); расталкиваний %d: отжато %d, брошено %d, растоптано %d, упор в копья %d" % [
				(f - esc_f) / 60, out, esc_n, ea2.size(), Unit.cav_plows, Unit.cav_plow_pushed, Unit.cav_plow_thrown, Unit.cav_plow_trampled, Unit.cav_plow_stops])
		# Живой щит: первые 4 с от контакта
		if not backs.is_empty() and f % 4 == 0 and (t_contact < 0.0 or float(f) / 60.0 - t_contact <= 4.0):
			var hp_b: float = 0.0
			for b1 in backs:
				if b1 == null or not is_instance_valid(b1) or (b1 as Unit).is_dead():
					continue
				var bu := b1 as Unit
				hp_b += bu.current_health
				if bu._down_until_ms > 0 or bu._fling_vel.x != 0.0 or bu._fling_vel.z != 0.0 or bu._cav_hit_ms > 0:
					back_touched[bu.get_instance_id()] = true
			back_loss = maxf(back_loss, 1.0 - hp_b / maxf(back_hp0, 1.0))
		if f % 30 != 0:
			continue
		var t: float = float(f) / 60.0
		var ca: Array = _alive(cav)
		var fa: Array = _alive(foes)
		if ca.is_empty() or fa.is_empty():
			print("  %5.1f с: бой окончен — всадников %d, врагов %d" % [t, ca.size(), fa.size()])
			break
		var st := [0, 0, 0]
		var charging := 0
		var reach := 0
		var panic := 0
		var flying := 0
		var no_tgt := 0
		var locked := 0
		var in_run := 0
		var xs: Array = []
		var strikes := 0
		var stale := 0
		var now: int = Unit.game_ms()
		for m in ca:
			var u: Unit = m
			var s: int = int(u.state)
			if s >= 0 and s <= 2:
				st[s] += 1
			if u.is_charging:
				charging += 1
			if u.is_panicked():
				panic += 1
			if u.target_lock:
				locked += 1
			if u.in_breakthrough():
				in_run += 1
			if u.is_flinging():
				flying += 1
			xs.append(u.global_position.x - x0)
			var idm: int = u.get_instance_id()
			max_x[idm] = maxf(float(max_x.get(idm, -INF)), u.global_position.x)
			strikes += int(u._strike_count)
			var tg = u.attack_target
			if tg == null or not is_instance_valid(tg):
				no_tgt += 1
			else:
				var d: float = Vector2(tg.global_position.x - u.global_position.x,
					tg.global_position.z - u.global_position.z).length()
				if d <= u.attack_range + 0.3:
					reach += 1
			var id: int = u.get_instance_id()
			var ls: Variant = last_strike.get(id)
			if ls == null or int(ls[0]) != int(u._strike_count):
				last_strike[id] = [int(u._strike_count), now]
			elif t_contact >= 0.0 and now - int(ls[1]) > 5000:
				stale += 1
		xs.sort()
		var med: float = float(xs[xs.size() / 2])
		var spread: float = float(xs[xs.size() - 1]) - float(xs[0])
		if t_contact >= 0.0 and t - t_contact >= 3.0 and at3.is_empty():
			var hurt := 0
			for fm3 in fa:
				if (fm3 as Unit).current_health < (fm3 as Unit).max_health * 0.98:
					hurt += 1
			at3 = [ca.size(), fa.size(), hurt]
		if t_contact >= 0.0 and t - t_contact <= 6.0:
			foe_curve.append("%.1f: %d" % [t - t_contact, fa.size()])
			if foe_half < 0:
				foe_half = fa.size()
		if t_contact < 0.0 and (Unit.cav_impacts_dealt > impacts0 or strikes > 0):
			t_contact = t
			foe_curve.append("0.0: %d" % fa.size())
			foe_alive_at_contact = fa.size()
			foe_x_contact = _median_x(foes)
			for k in last_strike.keys():
				last_strike[k] = [int(last_strike[k][0]), now]
		max_panic = maxi(max_panic, panic)
		samples += 1
		if t_contact >= 0.0 and float(fa.size()) >= float(n_foe) * 0.15:
			fight_samples += 1
			active_sum += float(reach + charging) / float(ca.size())
			stale_max = maxi(stale_max, stale)
			max_spread = maxf(max_spread, spread)
			deepest_med = maxf(deepest_med, med)
			idle_samples += st[0]
			if t - t_contact <= 5.0:
				foe_push = maxf(foe_push, _median_x(foes) - foe_x_contact)
		var foe_fly := 0
		for fm in fa:
			if (fm as Unit).is_flinging() or (fm as Unit).is_down():
				foe_fly += 1
		if (t_contact < 0.0 and f % 180 == 0) or (t_contact >= 0.0 and f % 60 == 0):
			print("  %5.1f с | всадн %2d: покой %2d ход %2d бой %2d | разгон %2d достают %2d без цели %2d замок %2d прорыв %2d | ударов Σ%3d | x мин %6.1f мед %6.1f макс %6.1f | 5с без удара %2d | паника %2d || врагов %3d (летят/лежат %2d) мед.x %+5.1f | таранов %d" % [
				t, ca.size(), st[0], st[1], st[2], charging, reach, no_tgt, locked, in_run, strikes,
				float(xs[0]), med, float(xs[xs.size() - 1]), stale, panic, fa.size(), foe_fly,
				_median_x(foes) - foe_x_start, Unit.cav_impacts_dealt - impacts0])
		strikes_prev = strikes

	var ca2: Array = _alive(cav)
	var fa2: Array = _alive(foes)
	print("\n── Итог: всадников %d из %d, врагов %d из %d, таранов %d, «двойных» %d, пик паники %d ──" % [
		ca2.size(), n_cav, fa2.size(), n_foe, Unit.cav_impacts_dealt - impacts0, Unit.cav_double_hits, max_panic])
	print("   прорывов %d, растоптано в прорыве %d, пересканирований %d; концы прорыва [проехал, тело, копья, рельеф, тяжёлый] %s" % [Unit.cav_runs, Unit.cav_run_hits, Unit.cav_rescans, str(Unit.cav_run_ends)])
	print("   УДАРНАЯ ВОЛНА: жребиев %d — убито %d, сбито и ранено %d; из них по второму отряду %d; прорыв кончен на выезде %d; «танк» проехал %.1f м, толчков %d" % [
		Unit.shock_kills + Unit.shock_downs, Unit.shock_kills, Unit.shock_downs, Unit.shock_second_hits,
		Unit.shock_exit_stops, Unit.shock_grind_m, Unit.shock_grind_pushes])
	# Импульс (ТЗ 15.11.2026): `dist=` — стартовая дистанция (короткий/длинный разгон)
	print("   ИМПУЛЬС: прорывов по импульсу %d, средняя глубина проезда %.2f м, раскидано без урона %d (на прорыв %.1f)" % [
		Unit.cav_momentum_runs, Unit.cav_momentum_depth / maxf(float(Unit.cav_momentum_runs), 1.0),
		Unit.cav_scatters, float(Unit.cav_scatters) / maxf(float(Unit.cav_momentum_runs), 1.0)])
	print("   ВКЛИНИВАНИЕ: встало внутри строя %d, средняя глубина %.2f м; веером отжато %d" % [
		Unit.cav_wedge_stops, Unit.cav_wedge_depth_sum / maxf(float(Unit.cav_wedge_stops), 1.0), Unit.cav_fan_pushes])
	print("   путь внутри тел в среднем на прорыв %.2f м" % (Unit.cav_in_sum / maxf(float(Unit.cav_runs), 1.0)))
	print("   УРОН ПО КОНТАКТУ: ударов %d, из них насмерть %d" % [Unit.cav_contact_hits, Unit.cav_contact_kills])
	print("   КОПЬЯ В ЛОБ: взаимных ударов %d — всадников убито %d, копейщиков убито %d, ранено и сбито %d" % [
		Unit.spear_clashes, Unit.spear_clash_rider_dead, Unit.spear_clash_spear_dead, Unit.spear_clash_spear_wound])
	print("   КУЛАК: ширина отряда на старте %.1f м, в миг контакта %.1f м; смен цели на взводе %d" % [w_start, w_contact, Unit.fist_retargets])
	print("   ЗАТАПТЫВАНИЕ: у траектории сбито с ног %d, под копытами погибло %d; ошеломлений после подъёма %d; копья вперёд перед ударом %d" % [Unit.cav_side_falls, Unit.cav_side_kills, Unit.stand_stuns, Unit.lance_poses])
	if not at3.is_empty():
		print("   ЧЕРЕЗ 3 с ОТ КОНТАКТА: всадников %d из %d, врагов %d из %d (раненых %d)" % [
			at3[0], n_cav, at3[1], n_foe, at3[2]])
	if back_kind != "":
		print("   ЖИВОЙ ЩИТ: задний отряд (%s) — летело/лежало/бито конём за 4 с от контакта: %d из 60; потеряно запаса за это время %.0f %%; живых в конце %d; прорывов остановлено о чужой отряд %d" % [
			back_kind, back_touched.size(), back_loss * 100.0, _alive(backs).size(), Unit.cav_shield_stops])
		if _Opt.cav_shock and cav_kind == "horseman":
			# Разворот 17.11.2026 (cav_shock): удар всадника идёт и во второй отряд
			verdict("11 ударная волна: за 4 с от контакта задний отряд задет (≥ 10 бойцов) и не выбит (≤ 60 % запаса)",
				back_touched.size() >= 10 and back_loss <= 0.6, "задето %d, потеряно %.1f %%" % [back_touched.size(), back_loss * 100.0])
		else:
			verdict("11 живой щит: за 4 с от контакта задний отряд не раскидан (≤ 2 бойцов) и не ранен (≤ 3 % запаса)",
				back_touched.size() <= 2 and back_loss <= 0.03, "задето %d, потеряно %.1f %%" % [back_touched.size(), back_loss * 100.0])
	print("   ПОТЕРИ ВРАГА ПО ВРЕМЕНИ от контакта (с: живых): %s" % str(foe_curve))
	verdict("1 контакт состоялся", t_contact >= 0.0, "на %.1f с" % t_contact)
	var passed := 0
	for k in max_x.keys():
		if float(max_x[k]) > foe_x_contact + 1.0:
			passed += 1
	# Разворот 16.11.2026 (cav_wedge + cav_contact_charge): всадник не пролетает
	# строй, а вязнет в нём, и строй не едет перед конём стенкой — прежние
	# «прошло за середину» и «строй сдвинут» остались мерой прежнего пути
	if _Opt.cav_shock and cav_kind == "horseman" and foe_kind != "spearman":
		# Разворот 17.11.2026: удар не растянут, а валит ряды сразу; всадник не встаёт
		verdict("2 ударная волна: ≥ 60 % всадников прошли за середину чужого строя",
			float(passed) >= float(n_cav) * 0.6, "%d из %d" % [passed, n_cav])
		verdict("2б ударная волна: жребиев не меньше половины чужого строя", Unit.shock_kills + Unit.shock_downs >= n_foe / 2,
			"жребиев %d, убито %d" % [Unit.shock_kills + Unit.shock_downs, Unit.shock_kills])
	elif _Opt.cav_wedge and _Opt.cav_contact_charge and foe_kind != "spearman":
		verdict("2 вклинивание: ≥ 60 % всадников встали внутри строя или прошли за его середину",
			float(Unit.cav_wedge_stops + passed) >= float(n_cav) * 0.6,
			"встало внутри %d, за середину %d из %d" % [Unit.cav_wedge_stops, passed, n_cav])
		verdict("2б урон по контакту растянут: в первые 0.5 с после касания гибнет ≤ 25 % врагов",
			foe_half >= int(float(n_foe) * 0.75), "живых через 0.5 с: %d из %d (сдвиг строя %.2f м)" % [foe_half, n_foe, foe_push])
	else:
		verdict("2 прорыв: за середину чужого строя прошло ≥ 40 % всадников", float(passed) >= float(n_cav) * 0.4,
			"%d из %d" % [passed, n_cav])
		verdict("2б масса: чужой строй сдвинут по ходу удара ≥ 0.5 м за 5 с", foe_push >= 0.5, "%.2f м" % foe_push)
	var act: float = active_sum / maxf(float(fight_samples), 1.0)
	verdict("3 непрерывность: в среднем ≥ 60 % всадников достают цель или в разгоне", act >= 0.6,
		"%.0f %%" % (act * 100.0))
	verdict("4 никто не стоит без удара дольше 5 с (допуск 3 всадника)", stale_max <= 3,
		"пик %d" % stale_max)
	verdict("5 отряд не рвётся (растяжка по оси удара ≤ 18 м)", max_spread <= 18.0, "пик %.1f м" % max_spread)
	verdict("6 паника в бою: не больше 5 всадников разом", max_panic <= 5, "пик %d" % max_panic)
	verdict("7 боеспособность: выбита ≥ половина врагов или цела ≥ половина всадников",
		float(fa2.size()) <= float(n_foe) * 0.5 or float(ca2.size()) >= float(n_cav) * 0.5,
		"врагов %d из %d, всадников %d из %d" % [fa2.size(), n_foe, ca2.size(), n_cav])
	# ── Потолок паники: жребий 100 %, потери до 8 живых — паники нет; до
	# потолка рода — бегут только оставшиеся
	var cap: int = _UStats.panic_alive_cap(cav_kind)
	if cap > 0 and ca2.size() > 8 and not fa2.is_empty():
		GameManager.panic_chance_override = 1.0
		for i in range(ca2.size() - 8):
			(ca2[i] as Unit).take_damage(1e12)
		var p8 := 0
		for f2 in range(240):
			await get_tree().physics_frame
			if f2 % 20 == 0:
				p8 = maxi(p8, _panicked(cav))
		var left8: int = _alive(cav).size()
		verdict("8 осталось %d из %d при жребии 100 %% — паники нет" % [left8, n_cav], p8 == 0, "паникуют %d" % p8)
		var ca3: Array = _alive(cav)
		for i in range(maxi(ca3.size() - cap, 0)):
			(ca3[i] as Unit).take_damage(1e12)
		var pc := 0
		for f3 in range(360):
			await get_tree().physics_frame
			if f3 % 20 == 0:
				pc = maxi(pc, _panicked(cav))
		verdict("9 у потолка (%d живых) паникуют не больше %d" % [cap, cap], pc <= cap, "паникуют %d" % pc)
		GameManager.panic_chance_override = -1.0
	else:
		print("  (блок паники пропущен: всадников %d, врагов %d, потолок %d)" % [ca2.size(), fa2.size(), cap])
	_finish()

## ── СЦЕНА ВЛАДЕЛЬЦА (ТЗ 17.11.2026, ночь): `scene=1` — три отряда всадников
## против трёх отрядов пехоты и ещё трёх за ними (`foe=`, `back=`, `sec=`,
## `bgap=` зазор между линиями). Приказ — ПКМ игрока, отряд на отряд напротив
func _run_scene() -> void:
	var foe_kind: String = String(_args.get("foe", "warrior"))
	var back_kind: String = String(_args.get("back", foe_kind))
	var sec: float = float(_args.get("sec", "30"))
	var bgap: float = float(_args.get("bgap", "6"))
	var am: bool = String(_args.get("am", "0")) == "1"
	var behind_peak: int = 0
	var behind_at: Array = []
	var runs_before: int = Unit.cav_runs
	var cav_fac: int = Constants.FACTION_PLAYER
	var foe_fac: int = Constants.FACTION_ENEMY
	var x0: float = _site.x
	var fronts: Array = []
	var backs: Array = []
	var cav: Array = []
	var front_sids: Array = []
	var cav_sids: Array = []
	var cgap: float = 0.55 * _UStats.formation_spacing_mult("horseman")
	for i in range(3):
		var z: float = float(i - 1) * 9.0
		var fr: Array = _squad(foe_kind, foe_fac, _site + Vector3(0, 0, z), 30, 10, 0.6, -1.0)
		front_sids.append(fr[0])
		fronts.append_array(fr[1])
		var br: Array = _squad(back_kind, foe_fac, _site + Vector3(1.8 + bgap, 0, z), 30, 10, 0.6, -1.0)
		backs.append_array(br[1])
		var cr: Array = _squad("horseman", cav_fac, _site + Vector3(-float(_args.get("dist", "45")), 0, float(i - 1) * 13.0), 30, 10, cgap, 1.0)
		cav_sids.append(cr[0])
		cav.append_array(cr[1])
		if am:
			# ТЗ 18.11.2026, п. 4: мув через атаку СКВОЗЬ позицию врага (как [A]+ПКМ)
			var sc = GameManager.main.selection_manager.squad_commander()
			var shift := Vector3(float(_args.get("dist", "45")) + 30.0, 0.0, 0.0)
			var c0: Vector2 = GameManager.squad_centre_xz(int(cr[0]))
			for m1 in cr[1]:
				var p1: Vector3 = (m1 as Unit).global_position + shift
				(m1 as Unit).command_move(GameManager.land_target(Vector3(p1.x, 0.0, p1.z)), false, Vector3(1.0, 0.0, 0.0))
			sc._register_am({int(cr[0]): true}, Vector3(c0.x, 0.0, c0.y) + shift, false, true)
		else:
			for m0 in cr[1]:
				(m0 as Unit).command_attack((fr[1] as Array)[5], true, true, true)
	await pframes(3)
	if not am and String(_args.get("stand", "0")) != "1":
		for i in range(3):
			GameManager.squad_attack_squad(front_sids[i], cav_sids[i], true)
	print("\n═════ СЦЕНА: 3 × 30 всадников → 3 × 30 %s + 3 × 30 %s (зазор %.0f м), %.0f с ═════" % [foe_kind, back_kind, bgap, sec])
	var back_x0: float = _median_x(backs)
	var t_contact: float = -1.0
	var front3: int = -1
	var back6: int = -1
	var lead_max: float = 0.0
	var med2: float = INF
	var med8: float = -INF
	var back_shift: float = 0.0
	var far_max: float = 0.0
	var far_frac: float = 0.0
	for f in range(int(sec * 60.0)):
		await get_tree().physics_frame
		if f % 120 == 0:
			_purge_wild(_site, 0.0)
		if f % 30 != 0:
			continue
		var t: float = float(f) / 60.0
		var ca: Array = _alive(cav)
		var fa: Array = _alive(fronts)
		var ba: Array = _alive(backs)
		if ca.is_empty() or (fa.is_empty() and ba.is_empty()):
			print("  %5.1f с: бой окончен — всадников %d, первая линия %d, вторая %d" % [t, ca.size(), fa.size(), ba.size()])
			break
		if t_contact < 0.0 and Unit.cav_impacts_dealt > 0:
			t_contact = t
		var xs: Array = []
		for m in ca:
			xs.append((m as Unit).global_position.x - x0)
		xs.sort()
		var med: float = float(xs[xs.size() / 2])
		var down := 0
		var panic := 0
		for e in fa + ba:
			if (e as Unit).is_down() or (e as Unit).is_flinging():
				down += 1
			if (e as Unit).is_panicked():
				panic += 1
		if t_contact >= 0.0:
			var dt: float = t - t_contact
			lead_max = maxf(lead_max, float(xs[xs.size() - 1]) - med)
			if dt >= 3.0 and front3 < 0:
				front3 = fa.size()
			if dt >= 6.0 and back6 < 0:
				back6 = ba.size()
			if dt >= 2.0 and med2 == INF:
				med2 = med
			if dt >= 2.0 and dt <= 10.0:
				med8 = maxf(med8, med)
			if not ba.is_empty():
				back_shift = maxf(back_shift, _median_x(ba) - back_x0)
			# ТЗ 18.11.2026, п. 5: сколько живых первой линии осталось ЗА спиной
			# конницы (дальше 1.5 м позади медианы всадников)
			if dt >= 3.0 and dt <= 9.0:
				var bh := 0
				for e5 in fa:
					if (e5 as Unit).global_position.x - x0 < med - 1.5:
						bh += 1
				behind_peak = maxi(behind_peak, bh)
				var fx5: Array = []
				for e6 in fa:
					fx5.append(snappedf((e6 as Unit).global_position.x - x0, 0.1))
				fx5.sort()
				print("        dt %.1f: позади %d; x первой линии мин %.1f / 25%% %.1f / мед %.1f / макс %.1f; конница мед %.1f; переносов %d" % [dt, bh,
					float(fx5[0]), float(fx5[fx5.size() / 4]), float(fx5[fx5.size() / 2]), float(fx5[fx5.size() - 1]), med, Unit.cav_carries])
				if int(dt * 2.0) % 4 == 0:
					behind_at.append(bh)
			if dt >= 6.0:
				var far_n := 0
				for m7 in ca:
					var c7: Vector2 = GameManager.squad_centre_xz((m7 as Unit).squad_id)
					if c7.is_finite():
						var p7: Vector3 = (m7 as Unit).global_position
						var d7: float = Vector2(p7.x - c7.x, p7.z - c7.y).length()
						far_max = maxf(far_max, d7)
						if d7 > 16.0:
							far_n += 1
				far_frac = maxf(far_frac, float(far_n) / float(ca.size()))
		if f % 60 == 0:
			var out7 := 0
			var st7 := [0, 0, 0]
			var worst7: float = 0.0
			for m8 in ca:
				var u8: Unit = m8
				var c8: Vector2 = GameManager.squad_centre_xz(u8.squad_id)
				if not c8.is_finite():
					continue
				var d8: float = Vector2(u8.global_position.x - c8.x, u8.global_position.z - c8.y).length()
				if d8 > 14.0:
					out7 += 1
					worst7 = maxf(worst7, d8)
					if int(u8.state) >= 0 and int(u8.state) <= 2:
						st7[int(u8.state)] += 1
			if out7 > 0:
				print("        вне кулака (> 14 м от центра отряда): %d, худший %.1f м; покой/ход/бой %s" % [out7, worst7, str(st7)])
			print("  %5.1f с | всадников %2d: x мин %6.1f мед %6.1f макс %6.1f | первая линия %2d из 90 | вторая %2d из 90 (сдвиг %+5.1f м) | лежат/летят %2d, паникуют %2d" % [
				t, ca.size(), float(xs[0]), med, float(xs[xs.size() - 1]), fa.size(), ba.size(),
				(_median_x(ba) - back_x0) if not ba.is_empty() else 0.0, down, panic])
	var ca2: Array = _alive(cav)
	print("\n── Итог сцены: всадников %d из 90, первая линия %d из 90, вторая %d из 90 ──" % [ca2.size(), _alive(fronts).size(), _alive(backs).size()])
	print("   УДАРНАЯ ВОЛНА: жребиев %d — убито %d, сбито и ранено %d; из них по второй линии %d; прорыв кончен на выезде %d; «танк» проехал %.1f м, толчков %d; ошеломлений %d" % [
		Unit.shock_kills + Unit.shock_downs, Unit.shock_kills, Unit.shock_downs, Unit.shock_second_hits,
		Unit.shock_exit_stops, Unit.shock_grind_m, Unit.shock_grind_pushes, Unit.stand_stuns])
	print("   ТОРМОЖЕНИЕ: встали в середине второго отряда %d, участок инерции кончился %d, выехали из тел и встали %d" % [Unit.shock_brake_stops, Unit.shock_inertia_stops, Unit.shock_exit_stops])
	verdict("S1 контакт состоялся", t_contact >= 0.0, "на %.1f с" % t_contact)
	verdict("S8 сбитые встают ВПЕРЕДИ конницы: за 3-9 с от контакта позади медианы всадников — не больше 6 живых первой линии (по 2 на отряд)",
		behind_peak <= 6, "пик %d; срезы %s" % [behind_peak, str(behind_at)])
	if am:
		verdict("S9 [A] сквозь позицию врага: разгон, таран и прорыв состоялись", Unit.cav_impacts_dealt >= 30 and Unit.cav_runs - runs_before >= 30,
			"таранов %d, прорывов %d" % [Unit.cav_impacts_dealt, Unit.cav_runs - runs_before])
	# Рыцари гибнут на 40-50 %, прочая пехота на 62-82 % (задеты не все — края строя)
	var keep: int = 58 if foe_kind == "warrior" else 45
	print("   во втором отряде прорыв погашен %d раз; возвратов оторвавшихся к цели у отряда %d, к центру отряда %d" % [Unit.shock_second_stops, Unit.shock_regroups, Unit.shock_homes])
	# Кулак (ТЗ 18.11.2026): худший за бой разброс всадников от центра СВОЕГО отряда
	verdict("S7 кулак: после 6 с от контакта дальше 16 м от центра своего отряда — не больше 10 % всадников", far_frac <= 0.10, "пик %.0f %%, худший %.1f м" % [far_frac * 100.0, far_max])
	verdict("S2 первая линия раздавлена: через 3 с живых ≤ %d из 90" % keep, front3 >= 0 and front3 <= keep, "%d из 90" % front3)
	verdict("S3 вторая линия полуразбита: через 6 с потеряла 10-70 %", back6 >= 27 and back6 <= 81, "%d из 90" % back6)
	verdict("S4 монолит: никто не уезжает вперёд дальше 12 м от медианы", lead_max <= 12.0, "пик %.1f м" % lead_max)
	verdict("S5 не встают: за 2-10 с от контакта отряд продвинулся ≥ 1 м", med8 - med2 >= 1.0, "%.1f м" % (med8 - med2))
	verdict("S6 вторая линия теснится: сдвинута по ходу удара ≥ 0.5 м", back_shift >= 0.5, "%.2f м" % back_shift)
	_finish()

func _panicked(men: Array) -> int:
	var n := 0
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead() and (u as Unit).is_panicked():
			n += 1
	return n

func _width_z(men: Array) -> float:
	var lo := INF
	var hi := -INF
	for m in _alive(men):
		var z: float = (m as Unit).global_position.z
		lo = minf(lo, z)
		hi = maxf(hi, z)
	return hi - lo if hi >= lo else 0.0

func _median_x(men: Array) -> float:
	var xs: Array = []
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			xs.append((u as Unit).global_position.x)
	if xs.is_empty():
		return INF
	xs.sort()
	return float(xs[xs.size() / 2])
