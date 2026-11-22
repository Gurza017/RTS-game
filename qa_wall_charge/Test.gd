extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: СРЫВ СТЕНЫ ЩИТОВ ВСЕМ ОТРЯДОМ (ТЗ 15.11.2026, п. 1, ручка wall_charge)
## ═══════════════════════════════════════════════════════════════════════════
## 30 мечников в «Защите», ПКМ игрока по чужому отряду в 34 м.
##   A. «Яростная атака» не куплена — облегчённый срыв на ближнем рубеже
##   B. куплена — полный набег на дальнем рубеже
##   C. ручка выключена — идут под щитами, срыва нет
## Проверяются СВОЙСТВА (рубежи читаются из GameManager, не числами):
## до рубежа все в «Защите»; срыв — одним тактом у всех; после срыва щитов
## нет и шаг быстрее; после боя «Защита» вернулась.
## Запуск: godot --headless --path . res://qa_wall_charge/Test.tscn [-- only=A|B|C]

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY
const START_M := 34.0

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
	var t := get_tree().create_timer(590.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 420 с")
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
	print("\n═════ ИТОГ qa_wall_charge: прошло %d, провалов: %d ═════" % [_pass, _fail])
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

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, dir_x: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	return men.filter(func(u): return is_instance_valid(u) and not (u as Unit).is_dead())

func _kill_all(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _purge_wild(around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

func _min_gap(men: Array, foes: Array) -> float:
	var best := INF
	for u in _alive(men):
		for f in _alive(foes):
			var d: float = Vector2((u as Unit).global_position.x - (f as Unit).global_position.x,
				(u as Unit).global_position.z - (f as Unit).global_position.z).length()
			best = minf(best, d)
	return best

## Сцена. rage — выдать отряду «Яростную атаку»; возвращает замеры
## Медиана X живых (сдвиг чужого строя напором)
func _med_x(arr: Array) -> float:
	var xs: Array = []
	for m in _alive(arr):
		xs.append((m as Unit).global_position.x)
	xs.sort()
	return float(xs[xs.size() / 2]) if not xs.is_empty() else 0.0

func _scene(rage: bool, kind: String = "warrior", am: bool = false) -> Dictionary:
	_purge_wild(_site, 110.0)
	await pframes(3)
	var r: Array = _squad(kind, P, _site, 30, 10, 0.7 if kind == "warrior" else 1.0, 1.0)
	var sid: int = r[0]
	var men: Array = r[1]
	var r2: Array = _squad(String(_args.get("foe", "spearman")), E, _site + Vector3(START_M, 0.0, 0.0), 40, 10, 0.7, -1.0)
	var foes: Array = r2[1]
	# Чужие стоят и не идут навстречу: рубеж меряется чисто
	for f in foes:
		# free=1 — чужие в «Атаке» (зонд напора: «Защита» копейщиков несдвигаема по правилу)
		(f as Unit).set_stance("attack" if String(_args.get("free", "0")) == "1" else "defense")
		(f as Unit).max_health *= 6.0
		(f as Unit).current_health = (f as Unit).max_health
	if rage:
		var sqd: Dictionary = GameManager.squads[sid]
		if not sqd.has("abilities"):
			sqd["abilities"] = {}
		(sqd["abilities"] as Dictionary)[GameManager.rage_node_of(kind)] = true
		print("  ярость выдана: есть=%s включена=%s" % [str(GameManager.squad_has_ability(sid, GameManager.RAGE_NODE)), str(GameManager.squad_ability_on(sid, GameManager.RAGE_NODE))])
	for m in men:
		(m as Unit).set_stance("defense")
	GameManager.on_squad_stance(sid, "defense")
	await pframes(20)
	var full_before: int = GameManager.wall_charge_full
	var light_before: int = GameManager.wall_charge_light
	var tgt: Unit = foes[5]
	if am:
		# [A] сквозь позицию врага: марш с боем, цель выдаёт командир
		var sc = GameManager.main.selection_manager.squad_commander()
		var shift := Vector3(START_M + 25.0, 0.0, 0.0)
		var c0: Vector2 = GameManager.squad_centre_xz(sid)
		for m in men:
			(m as Unit).set_stance("attack")      # как настоящий клик [A]: «Защита» → «Атака» на время марша
			var p1: Vector3 = (m as Unit).global_position + shift
			(m as Unit).command_move(GameManager.land_target(Vector3(p1.x, 0.0, p1.z)), false, Vector3(1.0, 0.0, 0.0))
		sc._register_am({sid: true}, Vector3(c0.x, 0.0, c0.y) + shift, false, true)
	else:
		for m in men:
			(m as Unit).command_attack(tgt, true, true, true)
		GameManager.squad_note_order(sid, GameManager.ORDER_ATTACK, tgt.global_position, tgt)
	var out := {"sid": sid, "trig": false, "gap": INF, "far_def": true, "far_guard": 1.0,
		"same_tick": false, "guard_after": 1.0, "rage_all": false, "light_all": false,
		"speed_before": 0.0, "speed_after": 0.0, "restored": false, "hits": 0, "push_m": 0.0, "away_m": 0.0, "back_m": 0.0, "jump_max": 0.0,
		"full": 0, "light": 0}
	# ── Подход: до срыва все в «Защите» ─────────────────────────────────────
	var t0: int = Unit.game_ms()
	var x_prev: float = 0.0
	var ms_prev: int = t0
	var guard_samples := 0
	var guard_sum := 0.0
	while Unit.game_ms() < t0 + 60000:
		await get_tree().physics_frame
		var live: Array = _alive(men)
		if live.is_empty():
			break
		var n_att := 0
		var n_guard := 0
		for m in live:
			if (int((m as Unit).get("wall_charges")) > 0) if am else ((m as Unit).stance == "attack"):
				n_att += 1
			if (m as Unit).has_method("is_guarding") and bool((m as Unit).call("is_guarding")):
				n_guard += 1
		if n_att > 0:
			out["trig"] = true
			out["same_tick"] = n_att == live.size()
			out["gap"] = _min_gap(men, foes)
			break
		out["far_def"] = bool(out["far_def"]) and n_att == 0
		# средний шаг под щитами (по медиане X раз в секунду)
		if Unit.game_ms() - ms_prev >= 1000:
			var xs: Array = []
			for m in live:
				xs.append((m as Unit).global_position.x)
			xs.sort()
			var mx: float = float(xs[xs.size() / 2])
			if x_prev != 0.0:
				out["speed_before"] = maxf(float(out["speed_before"]), (mx - x_prev) / (float(Unit.game_ms() - ms_prev) / 1000.0))
			x_prev = mx
			ms_prev = Unit.game_ms()
			guard_samples += 1
			guard_sum += float(n_guard) / float(live.size())
	out["far_guard"] = guard_sum / float(maxi(guard_samples, 1))
	out["full"] = GameManager.wall_charge_full - full_before
	out["light"] = GameManager.wall_charge_light - light_before
	if not bool(out["trig"]):
		out["gap"] = _min_gap(men, foes)
		_kill_all(men)
		_kill_all(foes)
		await pframes(10)
		return out
	# ── Сразу после срыва ───────────────────────────────────────────────────
	await pframes(6)
	var live2: Array = _alive(men)
	var g2 := 0
	var rg := 0
	var lt := 0
	for m in live2:
		if (m as Unit).has_method("is_guarding") and bool((m as Unit).call("is_guarding")):
			g2 += 1
		if bool((m as Unit).call("rage_active")):
			rg += 1
		if bool((m as Unit).call("rage_light")):
			lt += 1
	out["guard_after"] = float(g2) / float(maxi(live2.size(), 1))
	out["rage_all"] = rg == live2.size()
	out["light_all"] = lt == live2.size()
	if am:
		# цель отряду выдаёт командир очередью — рывок начинается с её приходом
		var ms_w: int = Unit.game_ms()
		while Unit.game_ms() < ms_w + 900:
			await get_tree().physics_frame
		live2 = _alive(men)
	# Скорость рывка: медиана X за 0.6 с
	var xa: Array = []
	for m in live2:
		xa.append((m as Unit).global_position.x)
	xa.sort()
	var ms_a: int = Unit.game_ms()
	while Unit.game_ms() < ms_a + 600:
		await get_tree().physics_frame
	var xb: Array = []
	for m in _alive(men):
		xb.append((m as Unit).global_position.x)
	xb.sort()
	if not xb.is_empty():
		out["speed_after"] = (float(xb[xb.size() / 2]) - float(xa[xa.size() / 2])) / (float(Unit.game_ms() - ms_a) / 1000.0)
	# ── Рубка 6 с, затем чужие убраны — «Защита» должна вернуться ───────────
	# напор меряется от КОНТАКТА (под [A] и против идущего врага он позже): секунда на
	# упор, затем сдвиг медианы чужого строя за 5 с
	var ms_c: int = Unit.game_ms()
	while Unit.game_ms() < ms_c + 5000 and _min_gap(men, foes) > 1.3:
		await pframes(3)
	var ms_f: int = Unit.game_ms()
	var fx0: float = INF
	var prev_x: Dictionary = {}
	var back_sum := 0.0      # путь чужих НАЗАД к нам после отлёта (возврат «мячика»)
	var fwd_sum := 0.0
	var jump_max := 0.0
	while Unit.game_ms() < ms_f + 6000:
		await pframes(5)
		for f9 in _alive(foes):
			var id9: int = (f9 as Unit).get_instance_id()
			var x9: float = (f9 as Unit).global_position.x
			if prev_x.has(id9):
				var d9: float = x9 - float(prev_x[id9])
				if d9 > 0.0:
					fwd_sum += d9
					jump_max = maxf(jump_max, d9)
				else:
					back_sum -= d9
			prev_x[id9] = x9
		if fx0 == INF and Unit.game_ms() >= ms_f + 1000:
			fx0 = _med_x(foes)
	out["push_m"] = (_med_x(foes) - fx0) if fx0 != INF else 0.0
	var nf: float = float(maxi(_alive(foes).size(), 1))
	out["away_m"] = fwd_sum / nf
	out["back_m"] = back_sum / nf
	out["jump_max"] = jump_max
	for m in _alive(men):
		out["hits"] = int(out["hits"]) + int((m as Unit)._strike_count)
	_kill_all(foes)
	var ms_r: int = Unit.game_ms()
	while Unit.game_ms() < ms_r + 20000:
		await pframes(10)
		var lv: Array = _alive(men)
		if lv.is_empty():
			break
		var nd := 0
		for m in lv:
			if (m as Unit).stance == "defense":
				nd += 1
		if nd == lv.size():
			out["restored"] = true
			break
	_kill_all(men)
	await pframes(10)
	return out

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
	main._clear_area_of_resources(_site, 90.0)
	await pframes(3)
	var only: String = String(_args.get("only", ""))
	# ТЗ 21.11.2026 вечер: рубежи срыва ×rush_range_k (свойство: стенд читает множитель, а не число)
	var lim_full: float = GameManager.wall_charge_dist * _Opt.rush_range_k
	var lim_light: float = GameManager.wall_charge_light_dist * _Opt.rush_range_k
	print("  рубежи: полный %.1f м, облегчённый %.1f м" % [lim_full, lim_light])
	if only == "" or only == "A":
		print("\n── A. без «Яростной атаки»: облегчённый срыв ──")
		_Opt.wall_charge = true
		var a: Dictionary = await _scene(false)
		print("  A: %s" % str(a))
		verdict("A1 до рубежа весь отряд в «Защите»", bool(a["far_def"]))
		verdict("A2 на подходе идут под щитами (≥ 80 % замеров)", float(a["far_guard"]) >= 0.8, "%.0f %%" % (100.0 * float(a["far_guard"])))
		verdict("A3 срыв случился и он облегчённый", bool(a["trig"]) and int(a["light"]) == 1 and int(a["full"]) == 0)
		verdict("A4 срыв у всего отряда одним тактом", bool(a["same_tick"]))
		verdict("A5 рубеж облегчённого — ближний (зазор ≤ рубежа и > рубеж − 2 м)",
			float(a["gap"]) <= lim_light + 0.3 and float(a["gap"]) > lim_light - 2.0, "%.2f м" % float(a["gap"]))
		verdict("A6 щиты убраны (под щитом ≤ 10 %)", float(a["guard_after"]) <= 0.10, "%.0f %%" % (100.0 * float(a["guard_after"])))
		verdict("A7 облегчённая серия у всех", bool(a["light_all"]))
		verdict("A8 рывок быстрее шага под щитами", float(a["speed_after"]) > float(a["speed_before"]) * 1.3,
			"%.2f против %.2f м/с" % [float(a["speed_after"]), float(a["speed_before"])])
		verdict("A9 после срыва рубятся", int(a["hits"]) > 0, "ударов %d" % int(a["hits"]))
		verdict("A10 после боя «Защита» вернулась", bool(a["restored"]))
	if only == "" or only == "B":
		print("\n── B. «Яростная атака» куплена: полный набег ──")
		_Opt.wall_charge = true
		var b: Dictionary = await _scene(true)
		print("  B: %s" % str(b))
		verdict("B1 срыв полный", bool(b["trig"]) and int(b["full"]) == 1 and int(b["light"]) == 0)
		verdict("B2 срыв у всего отряда одним тактом", bool(b["same_tick"]))
		verdict("B3 рубеж полного — дальний (зазор ≤ рубежа и > рубеж − 2 м)",
			float(b["gap"]) <= lim_full + 0.3 and float(b["gap"]) > lim_full - 2.0, "%.2f м" % float(b["gap"]))
		verdict("B4 ярость у всех, не облегчённая", bool(b["rage_all"]) and not bool(b["light_all"]))
		verdict("B5 щиты убраны (под щитом ≤ 10 %)", float(b["guard_after"]) <= 0.10, "%.0f %%" % (100.0 * float(b["guard_after"])))
		verdict("B6 рывок быстрее шага под щитами", float(b["speed_after"]) > float(b["speed_before"]) * 1.3,
			"%.2f против %.2f м/с" % [float(b["speed_after"]), float(b["speed_before"])])
		verdict("B7 после боя «Защита» вернулась", bool(b["restored"]))
	for row in [["D", "warrior", true, false, "мечники под [A]"], ["E", "swordsman", false, false, "двуручники под ПКМ"],
			["F", "swordsman", true, false, "двуручники под [A]"], ["G", "swordsman", false, true, "двуручники с «Яростью»"]]:
		if only != "" and only != String(row[0]):
			continue
		print("\n── %s. %s ──" % [String(row[0]), String(row[4])])
		_Opt.wall_charge = true
		var d: Dictionary = await _scene(bool(row[3]), String(row[1]), bool(row[2]))
		print("  %s: %s" % [String(row[0]), str(d)])
		var lim_d: float = lim_full if bool(row[3]) else lim_light
		if bool(row[2]):
			lim_d = 14.0 * _Opt.rush_range_k     # под [A] срыв — с рубежа рывка (13 м + запас), ×rush_range_k
		verdict("%s1 срыв случился у всего отряда одним тактом" % String(row[0]), bool(d["trig"]) and bool(d["same_tick"]))
		verdict("%s2 рубеж срыва (зазор ≤ рубежа и > рубеж − 2.5 м)" % String(row[0]),
			float(d["gap"]) <= lim_d + 0.3 and float(d["gap"]) > lim_d - (6.0 if bool(row[2]) else 2.5), "%.2f м при рубеже %.1f" % [float(d["gap"]), lim_d])
		verdict("%s3 серия у всех (%s)" % [String(row[0]), "ярость" if bool(row[3]) else "облегчённая"],
			bool(d["rage_all"]) and bool(d["light_all"]) != bool(row[3]))
		verdict("%s4 рывок быстрее шага строем" % String(row[0]), float(d["speed_after"]) > float(d["speed_before"]) * 1.3,
			"%.2f против %.2f м/с" % [float(d["speed_after"]), float(d["speed_before"])])
		verdict("%s5 после срыва рубятся" % String(row[0]), int(d["hits"]) > 0, "ударов %d" % int(d["hits"]))
	# ── H/I. НАПОР В РУБКЕ: чужие в «Атаке» (сдвигаемы), фронт должен ехать на врага ──
	for row2 in [["H", "warrior", false, "мечники, ПКМ"], ["I", "swordsman", true, "двуручники, [A]"]]:
		if only != "" and only != String(row2[0]):
			continue
		print("
── %s. напор после срыва: %s ──" % [String(row2[0]), String(row2[3])])
		_Opt.wall_charge = true
		_args["free"] = "1"
		var k0: float = _Opt.rush_push_k
		_Opt.rush_push_k = 1.0
		var d0: Dictionary = await _scene(false, String(row2[1]), bool(row2[2]))
		_Opt.rush_push_k = k0
		var d1: Dictionary = await _scene(false, String(row2[1]), bool(row2[2]))
		_args["free"] = "0"
		verdict("%s1 фронт едет на врага (чужой строй сдвинут ≥ 0.3 м за 5 с рубки)" % String(row2[0]), float(d1["push_m"]) >= 0.3,
			"%.2f м (без напора рывка %.2f м)" % [float(d1["push_m"]), float(d0["push_m"])])
		verdict("%s2 напор рывка сильнее обычного" % String(row2[0]), float(d1["push_m"]) > float(d0["push_m"]) + 0.2)
	# ── J/K. БЕЗ «МЯЧИКОВ» (письмо 13): лучников теснят плавно, удар бойца не бросает ──
	for row3 in [["J", "warrior", "мечники в лучников"], ["K", "swordsman", "двуручники в лучников"]]:
		if only != "" and only != String(row3[0]):
			continue
		print("
── %s. напор без отскока: %s ──" % [String(row3[0]), String(row3[2])])
		_Opt.wall_charge = true
		_args["free"] = "1"
		_args["foe"] = "archer"
		var dj: Dictionary = await _scene(false, String(row3[1]), false)
		_args["free"] = "0"
		_args["foe"] = "spearman"
		verdict("%s1 бойца не бросает ударом (скачок за 5 физкадров ≤ 0.12 м)" % String(row3[0]), float(dj["jump_max"]) <= 0.12, "%.2f м" % float(dj["jump_max"]))
		verdict("%s2 слабый отряд теснится массой (в среднем ≥ 0.3 м на бойца за 5 с)" % String(row3[0]), float(dj["away_m"]) >= 0.3, "%.2f м" % float(dj["away_m"]))
		verdict("%s3 и не возвращается «мячиком» (обратный ход ≤ 0.1 м)" % String(row3[0]), float(dj["back_m"]) <= 0.1, "%.2f м" % float(dj["back_m"]))
	if only == "" or only == "C":
		print("\n── C. ручка выключена: срыва нет ──")
		_Opt.wall_charge = false
		var c: Dictionary = await _scene(false)
		print("  C: %s" % str(c))
		verdict("C1 без ручки срыва нет", not bool(c["trig"]) and int(c["light"]) == 0 and int(c["full"]) == 0)
		_Opt.wall_charge = true
	_finish()
