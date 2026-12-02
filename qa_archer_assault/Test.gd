extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ЛУЧНИКИ МОЛЧАТ ПРИ ВРАГЕ В ДАЛЬНОСТИ (жалоба владельца 23.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## «Лучники под [A] приходят, встают и НЕ СТРЕЛЯЮТ — ни по троллям, ни по
## гоблинам; лучник, стоящий после приказа, не бьёт врагов и троллей в
## радиусе». Ровное поле песочницы, армия игрока: 10 отрядов лучников
## (кузница как в партии: дальность 25, залп), 5 мечников, 5 копейщиков; против
## — орда (гоблины, большой гоблин, тролли). Сцены:
##   a — [A] в точку ЗА врагом, орда идёт навстречу;
##   b — [A] в точку ПЕРЕД врагом (стоп), орда стоит;
##   c — покой (стойка «Вольно»), орда входит в радиус;
##   d — один тролль в радиусе стоящих лучников (сначала стоит, потом идёт);
##   e — приказ хода исполнен, стоят; потом подходит орда;
##   f — покой в «Защите», орда входит в радиус.
## Брод — отдельная сцена qa_archer_assault/Ford.tscn (нужна карта с рекой).
## Учёт (Meter.gd поверх qa_am_archers_mass/Diag): раз в 0.5 с у каждого живого
## стрелка — есть ли враг в дальности (сквозь глухой лес не считается); если
## есть дольше перезарядки + 2.5 с без выстрела — «молчит», снимок причины.
## Вердикты-свойства: доля молчащих ≤ 5 %, стрелявших за окно ≥ 80 %
## стрелко-тактов, никто не молчит дольше 10 с; сцена дала контакт.
##   godot --headless --path . res://qa_archer_assault/Test.tscn -- [only=a,b,…]
##       [forge=none|id,id] [knob=имя:значение]

const _Opt := preload("res://scripts/perf_config.gd")
const _Meter := preload("res://qa_archer_assault/Meter.gd")
const _DiagT := preload("res://qa_am_archers_mass/Diag.gd")

const _SafetyC := preload("res://scripts/qa/SafetyCounters.gd")
var _sc0: Dictionary = {}
var main = null
var sb = null
var _only: Array = []
var _forge: Array = ["archer_1a", "archer_2a", "archer_3a", "archer_1d"]
var _pass := 0
var _fail := 0
var _fails: Array = []
var _sum: Array = []
var _j_troll: Unit = null
var _j_away_t := -1.0

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:
		_fail += 1
		_fails.append(t)
	print("  ВЕРДИКТ %s: %s  — %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", d])

func _ready() -> void:
	Unit.dbg_order_src = true
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("only="): _only = Array(s.substr(5).split(","))
		elif s == "forge=none": _forge = []
		elif s.begins_with("forge="): _forge = Array(s.substr(6).split(","))
	var dog := Timer.new()
	dog.wait_time = 1500.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился — НЕ ПРОШЛО; провалов: %d" % (_fail + 1))
		get_tree().quit(1))
	add_child(dog)
	dog.start()
	call_deferred("_run")

func _alive(sids: Array) -> Array:
	var out: Array = []
	for sid in sids:
		var sq: Variant = GameManager.squads.get(sid)
		if sq == null:
			continue
		for m in ((sq as Dictionary)["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				out.append(m)
	return out

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	_sc0 = _SafetyC.snap(main.selection_manager)
	sb = main.get("dev_sandbox")
	if sb == null:
		print("НЕ ПРОШЛО: песочница не поднялась; провалов: 1")
		get_tree().quit(1)
		return
	for nid in _forge:
		GameManager.finish_research(Constants.FACTION_PLAYER, String(nid))
	for sc in ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]:
		if not _only.is_empty() and not (sc in _only):
			continue
		await _purge()
		await _scene(sc)
		sb.clear_all()
		await pframes(40)
	print("\n═════ СВОДКА qa_archer_assault ═════")
	for l in _sum:
		print("  " + String(l))
	for t in _fails:
		print("  НЕ ПРОШЛО: %s" % String(t))
	print(_SafetyC.line(_sc0, main.selection_manager))
	print("═════ ИТОГ qa_archer_assault: прошло %d, провалов: %d ═════" % [_pass, _fail])
	Engine.remove_meta("sandbox_force")
	get_tree().quit(0)

## ИЗОЛЯЦИЯ СЦЕНЫ: песочница чистит только свои записи, а бойцы прошлых
## сцен (бежавшие, разорванные отряды, отбившиеся гоблины) могли остаться на
## поле и сорвать контакт следующей сцене (h в общем прогоне: «контакт 6»).
## Всех живых бойцов любой стороны — смертью (правило снятия строки ядра),
## затем проверка: на поле ноль
func _purge() -> void:
	sb.clear_all()
	await pframes(10)
	var n := 0
	for fac in range(Constants.FACTION_COUNT):
		for e in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
			if not is_instance_valid(e):
				continue
			var u := e as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			u.take_damage(1.0e12, null)
			n += 1
	await pframes(30)
	var left := 0
	for fac in range(Constants.FACTION_COUNT):
		for e in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
			if is_instance_valid(e) and not (e as Unit).is_dead() and not (e as Unit).garrisoned:
				left += 1
	print("  зачистка перед сценой: снято %d бойцов, осталось живых %d" % [n, left])

## Угроза: чужой боец, чья цель — наш боец (идёт на наших или бьёт)
func _is_threat(e) -> bool:
	if e == null or not is_instance_valid(e):
		return false
	var t = (e as Unit).attack_target
	if t == null or not is_instance_valid(t) or not (t is Unit):
		return false
	return (t as Unit).faction == Constants.FACTION_PLAYER

func _foes_now() -> Array:
	var out: Array = []
	for f in [Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]:
		for e in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(e) and not (e as Unit).is_dead() and not (e as Unit).garrisoned:
				out.append(e)
	return out

## Орда: 4 отряда гоблинов, большой гоблин, два тролля — по фронту вдоль Z
func _horde(at: Vector3, X: Vector3, Z: Vector3) -> Array:
	var out: Array = []
	for i in range(4):
		out.append(sb.spawn("goblin_spearman", 1, at + Z * ((float(i) - 1.5) * 16.0), 0, -X))
	out.append(sb.spawn("big_goblin", 1, at + X * 10.0 - Z * 8.0, 0, -X))
	out.append(sb.spawn("troll", 1, at + X * 8.0 + Z * 6.0, 1, -X))
	out.append(sb.spawn("troll", 1, at + X * 8.0 - Z * 26.0, 1, -X))
	return out

## Каждому чужому — ближайший наш (сначала рукопашные, без них — стрелки)
func _horde_attack(foes: Array, ours: Array) -> void:
	var ml: Array = _alive(ours)
	if ml.is_empty():
		return
	for f in _alive(foes):
		var fu := f as Unit
		var best: Unit = null
		var bd := INF
		for m in ml:
			var d: float = fu.global_position.distance_to((m as Unit).global_position)
			if d < bd:
				bd = d
				best = m
		if best != null:
			fu.command_attack(best, true)

func _select(men: Array) -> void:
	var sm = main.selection_manager
	sm.selected_units = []
	for u in men:
		(u as Unit).set_selected(true)
		sm.selected_units.append(u)
	if sm.has_method("_sel_rebuild"):
		sm._sel_rebuild()
	GameManager.on_selection_changed(sm.selected_units)

func _set_stance(sids: Array, st: String) -> void:
	for sid in sids:
		for m in _alive([sid]):
			(m as Unit).set_stance(st)
		GameManager.on_squad_stance(int(sid), st)

func _scene(sc: String) -> void:
	var c: Vector3 = sb.center
	var X := Vector3(1.0, 0.0, 0.0)
	var Z := Vector3(0.0, 0.0, 1.0)
	sb.set("_right_faction", Constants.FACTION_GOBLIN)
	var spear: Array = []
	var sword: Array = []
	var arch: Array = []
	var foes: Array = []
	var with_melee: bool = sc != "d" and sc != "g" and sc != "j"
	for i in range(10):
		var zz: float = (float(i % 5) - 2.0) * 14.0
		arch.append(sb.spawn("archer", 0, c - X * (18.0 + float(i / 5) * 8.0) + Z * zz, 0, X))
	if with_melee:
		for i in range(5):
			spear.append(sb.spawn("spearman", 0, c + Z * ((float(i) - 2.0) * 14.0), 0, X))
			sword.append(sb.spawn("warrior", 0, c - X * 8.0 + Z * ((float(i) - 2.0) * 14.0), 0, X))
	await pframes(10)
	var a_all: Array = _alive(arch)
	var rng: float = (a_all[0] as Unit).attack_range
	var title := ""
	var sec := 50.0
	var sm = main.selection_manager
	var melee: Array = spear + sword
	var post_t := -1.0      # когда отдать орде приказ идти (с начала учёта)
	var unfreeze_t := -1.0
	if sc == "a":
		title = "a: [A] в точку за врагом, орда идёт навстречу"
		foes = _horde(c + X * 60.0, X, Z)
		await pframes(5)
		_select(_alive(arch + melee))
		sm.order_at_world(c + X * 110.0, true)
		post_t = 4.0
		sec = 55.0
	elif sc == "b":
		title = "b: [A] в точку перед врагом (стоп), орда стоит"
		foes = _horde(c + X * 62.0, X, Z)
		await pframes(5)
		for sid in foes:
			_set_stance([sid], "defense")
		_select(_alive(arch + melee))
		sm.order_at_world(c + X * 40.0, true)
		sec = 55.0
	elif sc == "c" or sc == "f":
		title = "%s: покой (%s), орда входит в радиус" % [sc, "Вольно" if sc == "c" else "Защита"]
		if sc == "f":
			_set_stance(arch + melee, "defense")
		foes = _horde(c + X * 70.0, X, Z)
		post_t = 1.0
		sec = 50.0
	elif sc == "d":
		title = "d: один тролль в радиусе стоящих лучников (стоит 15 с, потом идёт)"
		foes.append(sb.spawn("troll", 1, c - X * 18.0 + X * (rng * 0.7) + Z * 4.0, 1, -X))
		await pframes(5)
		for f in _alive(foes):
			(f as Unit).set_tick(false)
			(f as Unit).sync_row()
		unfreeze_t = 15.0
		sec = 40.0
	elif sc == "g":
		title = "g: покой у кромки леса — ближняя группа за лесом, дальняя на виду в дальности"
		# Лесная стена x = c-10 м, z от -44 до -4 (два ряда стволов, как в qa_forest_los)
		for k in range(21):
			var wz: float = c.z - 44.0 + float(k) * 2.0
			GameManager.army.forest_add(c.x - 10.0, wz, 1.2)
			GameManager.army.forest_add(c.x - 8.0, wz, 1.2)
		foes.append(sb.spawn("goblin_spearman", 1, c - X * 2.0 - Z * 18.0, 0, -X))
		foes.append(sb.spawn("goblin_spearman", 1, c - X * 6.0 + Z * 8.0, 0, -X))
		foes.append(sb.spawn("troll", 1, c - X * 2.0 - Z * 30.0, 1, -X))
		await pframes(5)
		for fo in _alive(foes):
			(fo as Unit).set_tick(false)
			(fo as Unit).sync_row()
		sec = 25.0
	elif sc == "h" or sc == "i":
		title = "%s: [A] в пустую точку исполнен, стоят 10 с; потом %s" % [sc,
			"подходит орда" if sc == "h" else "два тролля заходят во фланг лучникам"]
		_select(_alive(arch + melee))
		sm.order_at_world(c + X * 12.0, true)
		if sm.has_method("order_queue_flush"):
			sm.order_queue_flush()
		var g2 := 0
		while g2 < 25 * 60:
			await get_tree().physics_frame
			g2 += 1
			if g2 > 120 and g2 % 30 == 0:
				var mv := 0
				for u in _alive(arch + melee):
					if (u as Unit).state == Unit.State.MOVING:
						mv += 1
				if mv == 0:
					break
		var amn := 0
		for sid in arch:
			if GameManager.am_marching.has(int(sid)):
				amn += 1
		print("  дошли за %.1f с; отрядов лучников ещё под [A]: %d" % [float(g2) / 60.0, amn])
		await pframes(10 * 60)
		if sc == "h":
			# С ФЛАНГА И НА ЛУЧНИКОВ: с фронта орду встречали рукопашные, и до
			# дальности стрелков она не доходила за всю сцену (контакт 6)
			foes = _horde(c - X * 8.0 - Z * 90.0, -Z, X)
		else:
			foes.append(sb.spawn("troll", 1, c + X * 0.0 - Z * 75.0, 1, Z))
			foes.append(sb.spawn("troll", 1, c - X * 10.0 - Z * 80.0, 1, Z))
		post_t = 1.0
		sec = 55.0
	elif sc == "j":
		title = "j: ПКМ по троллю (замок), тролль уходит за дальность, гоблины идут на стрелков"
		var tsid: int = sb.spawn("troll", 1, c - X * 18.0 + X * (rng + 6.0), 1, -X)
		foes.append(tsid)
		foes.append(sb.spawn("goblin_spearman", 1, c - X * 18.0 + X * (rng * 0.6) + Z * 30.0, 0, -X))
		await pframes(5)
		for fo in _alive(foes):
			(fo as Unit).set_tick(false)
			(fo as Unit).sync_row()
		var tr: Unit = _alive([tsid])[0]
		for u in _alive(arch):
			(u as Unit).command_attack(tr, true, false, true)
		_j_troll = tr
		_j_away_t = 10.0
		sec = 40.0
	elif sc == "e":
		title = "e: приказ хода исполнен, стоят 12 с; потом подходит орда"
		_select(_alive(arch + melee))
		sm.order_at_world(c + X * 12.0, false)
		if sm.has_method("order_queue_flush"):
			sm.order_queue_flush()
		var g := 0
		while g < 20 * 60:
			await get_tree().physics_frame
			g += 1
			if g > 60 and g % 30 == 0:
				var moving := 0
				for u in _alive(arch):
					if (u as Unit).state == Unit.State.MOVING:
						moving += 1
				if moving == 0:
					break
		await pframes(12 * 60)
		foes = _horde(c + X * 85.0, X, Z)
		post_t = 1.0
		sec = 55.0
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	var meter = _Meter.new(_alive(arch))
	print("\n═════ %s: лучников %d (10 отр.), рукопашных %d, дальность %.1f м, перезарядка %.2f с, залп %s, окно молчания %.1f с ═════" % [
		title, meter.diag.archers.size(), _alive(melee).size(), rng, (a_all[0] as Unit).attack_cooldown,
		str(GameManager.squad_volley_mode(int(arch[0]))), float(meter.silent_ms) * 0.001])
	var frames_n: int = int(sec * 60.0)
	var f := 0
	while f < frames_n:
		await get_tree().physics_frame
		f += 1
		var t: float = float(f) / 60.0
		if post_t >= 0.0 and t >= post_t:
			post_t = -1.0
			_horde_attack(foes, arch if (melee.is_empty() or sc == "i" or sc == "h") else melee)
		if _j_away_t >= 0.0 and t >= _j_away_t:
			_j_away_t = -1.0
			# Тролль «уходит» за дальность, но в поле зрения замка (дальность × 3)
			if is_instance_valid(_j_troll) and not _j_troll.is_dead():
				var tp0: Vector3 = _j_troll.global_position + X * 22.0
				_j_troll.global_position = Vector3(tp0.x, GameManager.get_terrain_height(tp0.x, tp0.z), tp0.z)
				_j_troll.sync_row()
			# Гоблины идут на стрелков (самооборона под замком); стоящая
			# приманка — случай qa_target_lock F2, там залп не переводится
			var tgt0: Array = _alive(arch)
			for fo in _alive(foes):
				var fu := fo as Unit
				if fu == _j_troll or tgt0.is_empty():
					continue
				fu.set_tick(true)
				var bn: Unit = tgt0[0]
				for a0 in tgt0:
					if (a0 as Unit).global_position.distance_squared_to(fu.global_position) < bn.global_position.distance_squared_to(fu.global_position):
						bn = a0
				fu.command_attack(bn, true)
		if unfreeze_t >= 0.0 and t >= unfreeze_t:
			unfreeze_t = -1.0
			for u in _alive(foes):
				(u as Unit).set_tick(true)
			_horde_attack(foes, arch)
		if f % 30 != 0:
			continue
		# j: пока тролль в дальности, стрелки по ПКМ идут к нему мимо гоблинов —
		# это исполнение приказа; судим с момента, как цель замка ушла
		if sc == "j" and t < 10.5:
			continue
		var fa: Array = _foes_now()
		# j: молчание судится только при УГРОЗЕ в дальности (чужой, чья цель —
		# наш боец) — условие правки archer_lock_idle_fire. Стоящая приманка
		# под замком по правилу qa_target_lock F2 залпа не получает и не судится.
		# Переходный эпизод «гоблины только тронулись» покрывает окно молчания
		# (перезарядка + 2.5 с) от момента, как враг стал угрозой
		var fj: Array = fa
		if sc == "j":
			fj = []
			for e in fa:
				if _is_threat(e):
					fj.append(e)
		meter.sample(fj, [])
		if f % 300 == 0:
			var st := {}
			for a in _alive(arch):
				var k: String = _DiagT.state_name((a as Unit).state)
				st[k] = int(st.get(k, 0)) + 1
			print("  %4.0f с | лучников %s | стрелявших %.0f %% | молчавших %d из %d | выстрелов %d | врагов %d" % [
				t, str(st), meter.diag.fired_frac() * 100.0, meter.silent.size(), meter.engaged_n(),
				meter.diag.shots_total, fa.size()])
		if _alive(arch).is_empty():
			break
		if fa.is_empty() and f > 600:
			print("  %4.0f с: врагов не осталось" % t)
			break
	meter.report("учёт %s" % sc)
	var tag: String = sc.to_upper()
	verdict("%s0 сцена дала контакт: ≥ 30 стрелков видели врага в дальности" % tag, meter.engaged_n() >= 30,
		"%d" % meter.engaged_n())
	verdict(("%s1 доля молчащих (угроза в дальности > окна, выстрела нет) ≤ 5 %%" if sc == "j" else "%s1 доля молчащих (враг в дальности > окна, выстрела нет) ≤ 5 %%") % tag, meter.silent_frac() <= 0.05,
		"%d из %d (%.0f %%)" % [meter.silent.size(), meter.engaged_n(), meter.silent_frac() * 100.0])
	verdict("%s2 стрелявших за окно ≥ 80 %% стрелко-тактов с врагом в дальности" % tag, meter.diag.fired_frac() >= 0.80,
		"%.0f %% из %d" % [meter.diag.fired_frac() * 100.0, meter.diag.can_samples])
	verdict("%s3 никто не молчит дольше 10 с при враге в дальности" % tag, meter.diag.max_silent_ms <= 10000,
		"наибольшее %.1f с" % (float(meter.diag.max_silent_ms) * 0.001))
	_sum.append("%s: молчавших %d из %d (%.0f %%), стрелявших %.0f %%, макс. молчание %.1f с, выстрелов %d" % [
		title, meter.silent.size(), meter.engaged_n(), meter.silent_frac() * 100.0, meter.diag.fired_frac() * 100.0,
		float(meter.diag.max_silent_ms) * 0.001, meter.diag.shots_total])
	if sc == "g":
		for k in range(21):
			var wz2: float = c.z - 44.0 + float(k) * 2.0
			GameManager.army.forest_remove(c.x - 10.0, wz2)
			GameManager.army.forest_remove(c.x - 8.0, wz2)
