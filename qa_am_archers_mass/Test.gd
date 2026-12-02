extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: МАССОВЫЕ ЛУЧНИКИ ПОД [A] И ПО КЛИКУ (ТЗ 22.11.2026, главный баг)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба владельца (партия .exe 22.11): лучники под [A] делают пару выстрелов
## или не стреляют вовсе — ни по постройкам на штурме, ни по врагу в замесе;
## задние ряды слипаются в кашу. Сцены (песочница, приказ — тем же путём, что
## у игрока: order_at_world(…, true) / command_attack(цель, forced, lock)):
##   A — замес: 4 отряда копейщиков + 8 отрядов лучников (две линии) под [A]
##       сквозь армию красного (6 отрядов, живая, идёт навстречу);
##   B — штурм: 2 копейщика + 6 отрядов лучников под [A] на скопление
##       построек красного (башни, дома, бараки) без защитников;
##   C — клик: 4 отряда лучников ПКМ по дальнему отряду красного, ближний
##       отряд стоит в дальности сбоку (стрелять — в указанный);
##   D — штурм с защитниками: B + 3 отряда красных у построек.
## Учёт — qa_am_archers_mass/Diag.gd: раз в 0.5 с, враг (боец или постройка)
## в дальности лука — стрелял ли за 4 с; эпизоды молчания > 4 с с причиной.
## Вердикты — свойства: доля стрелявших, длинное молчание, выстрелы по
## постройкам, доля выстрелов в отряд-цель, отряды лучников не слиплись.
##   godot --headless --path . res://qa_am_archers_mass/Test.tscn -- [only=a|b|c|d] [knob=имя:значение]

const _Opt := preload("res://scripts/perf_config.gd")
const _Diag := preload("res://qa_am_archers_mass/Diag.gd")

var main = null
var sb = null
var _only := ""
# Кузница как в партии владельца 22.11: дальность 25 (потолок) и залп включён
var _forge: Array = ["archer_1a", "archer_2a", "archer_3a", "archer_1d"]
var _pass := 0
var _fail := 0

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s  — %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", d])

func _ready() -> void:
	Unit.dbg_order_src = true
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("only="): _only = s.substr(5)
		elif s == "forge=none": _forge = []
		elif s.begins_with("forge="): _forge = Array(s.substr(6).split(","))
	var dog := Timer.new()
	dog.wait_time = 1200.0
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
	sb = main.get("dev_sandbox")
	if sb == null:
		print("НЕ ПРОШЛО: песочница не поднялась; провалов: 1")
		get_tree().quit(1)
		return
	for nid in _forge:
		GameManager.finish_research(Constants.FACTION_PLAYER, String(nid))
	for sc in ["a", "b", "c", "d"]:
		if _only != "" and _only != sc:
			continue
		await _scene(sc)
		sb.clear_all()
		_drop_buildings()
		await pframes(30)
	print("═════ ИТОГ qa_am_archers_mass: прошло %d, провалов: %d ═════" % [_pass, _fail])
	Engine.remove_meta("sandbox_force")
	get_tree().quit(0)

var _blds: Array = []
var _pair_log := 0
var _wrong_src: Dictionary = {}

func _drop_buildings() -> void:
	for b in _blds:
		if is_instance_valid(b) and not (b as Building).is_dead():
			(b as Building).take_damage(1.0e9)
	_blds.clear()

func _add_bld(script_path: String, p: Vector3) -> Building:
	var b: Building = load(script_path).new()
	b.faction = Constants.FACTION_ENEMY
	main.world_add(b)
	b.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
	_blds.append(b)
	return b

func _foes_now() -> Array:
	var out: Array = []
	for f in [Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]:
		for e in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(e) and not (e as Unit).is_dead() and not (e as Unit).garrisoned:
				out.append(e)
	return out

func _blds_now() -> Array:
	var out: Array = []
	for b in _blds:
		if is_instance_valid(b) and not (b as Building).is_dead():
			out.append(b)
	return out

## Слиплись ли отряды лучников: доля стрелков, стоящих ближе к центру ЧУЖОГО
## отряда лучников, чем к своему (медианы); пары центров ближе 3 м
func _clump(arch: Array) -> Vector2:
	var cs: Dictionary = {}
	for sid in arch:
		var c: Vector2 = GameManager.squad_centre_xz(sid)
		if c != Vector2.INF and not _alive([sid]).is_empty():
			cs[sid] = c
	var stray := 0
	var n := 0
	for sid in cs:
		var own: Vector2 = cs[sid]
		for m in _alive([sid]):
			var p: Vector3 = (m as Node3D).global_position
			var q := Vector2(p.x, p.z)
			n += 1
			var d_own: float = q.distance_to(own)
			for s2 in cs:
				if s2 != sid and q.distance_to(cs[s2]) < d_own - 0.5:
					stray += 1
					break
	var pairs := 0
	var ks: Array = cs.keys()
	for i in range(ks.size()):
		for j in range(i + 1, ks.size()):
			if (cs[ks[i]] as Vector2).distance_to(cs[ks[j]]) < 3.0:
				pairs += 1
				if _pair_log < 6:
					_pair_log += 1
					var cm = main.selection_manager._squad_cmd()
					var sa: Dictionary = cm._am.get(ks[i], {})
					var sb2: Dictionary = cm._am.get(ks[j], {})
					print("      ПАРА %d-%d: центры (%.1f, %.1f) / (%.1f, %.1f), линия %s/%s мс назад, бой %s/%s, [A] %s/%s" % [ks[i], ks[j],
						(cs[ks[i]] as Vector2).x, (cs[ks[i]] as Vector2).y, (cs[ks[j]] as Vector2).x, (cs[ks[j]] as Vector2).y,
						str(Unit.game_ms() - int(sa.get("line_t", -100000))), str(Unit.game_ms() - int(sb2.get("line_t", -100000))),
						str(sa.get("fighting", "-")), str(sb2.get("fighting", "-")), str(cm._am.has(ks[i])), str(cm._am.has(ks[j]))])
					print("        бронь: ", cm._line_res.get(ks[i]), " / ", cm._line_res.get(ks[j]), " расцепок ", cm.declumps, " оставлено ", cm.line_stays, " линий ", cm.archer_lines)
	return Vector2(float(stray) / float(maxi(n, 1)), float(pairs))

func _scene(sc: String) -> void:
	var c: Vector3 = sb.center
	var X := Vector3(1.0, 0.0, 0.0)
	var Z := Vector3(0.0, 0.0, 1.0)
	sb.set("_right_faction", Constants.FACTION_ENEMY)
	var melee: Array = []
	var arch: Array = []
	var foes: Array = []
	var title := ""
	var sec := 45.0
	var dest: Vector3 = c + X * 70.0
	var target_sid := 0
	if sc == "a":
		title = "A: замес — 4 копейщика + 8 лучников под [A] сквозь армию красного (6 отрядов, живая)"
		for i in range(4):
			melee.append(sb.spawn("spearman", 0, c - X * 20.0 + Z * ((float(i) - 1.5) * 13.0), 0, X))
		for i in range(8):
			var zz: float = (float(i % 4) - 1.5) * 13.0
			arch.append(sb.spawn("archer", 0, c - X * (32.0 + float(i / 4) * 8.0) + Z * zz, 0, X))
		for i in range(6):
			var kind: String = "warrior" if i % 2 == 0 else "spearman"
			foes.append(sb.spawn(kind, 1, c + X * 25.0 + Z * ((float(i % 3) - 1.0) * 16.0) + X * float(i / 3) * 8.0, 0, -X))
		sec = 50.0
	elif sc == "b" or sc == "d":
		title = "%s: штурм — 2 копейщика + 6 лучников под [A] на постройки красного%s" % [
			sc.to_upper(), " с защитниками (3 отряда)" if sc == "d" else " без защитников"]
		for i in range(2):
			melee.append(sb.spawn("spearman", 0, c - X * 30.0 + Z * ((float(i) - 0.5) * 14.0), 0, X))
		for i in range(6):
			var zz2: float = (float(i % 3) - 1.0) * 13.0
			arch.append(sb.spawn("archer", 0, c - X * (42.0 + float(i / 3) * 8.0) + Z * zz2, 0, X))
		_add_bld("res://scripts/Tower.gd", c + X * 10.0 - Z * 14.0)
		_add_bld("res://scripts/Tower.gd", c + X * 10.0 + Z * 14.0)
		_add_bld("res://scripts/House.gd", c + X * 22.0)
		_add_bld("res://scripts/House.gd", c + X * 30.0 - Z * 10.0)
		_add_bld("res://scripts/Barracks.gd", c + X * 34.0 + Z * 12.0)
		dest = c + X * 26.0
		if sc == "d":
			for i in range(3):
				foes.append(sb.spawn("spearman" if i != 1 else "warrior", 1, c + X * 16.0 + Z * ((float(i) - 1.0) * 14.0), 0, -X))
		sec = 50.0
	elif sc == "c":
		title = "C: клик — 4 лучника ПКМ по дальнему отряду красного, ближний стоит в дальности"
		for i in range(4):
			arch.append(sb.spawn("archer", 0, c - X * 20.0 + Z * ((float(i) - 1.5) * 12.0), 0, X))
		# Ближний — в дальности лука сбоку; цель — дальше дальности, подходить
		var rc: float = (_alive(arch)[0] as Unit).attack_range
		foes.append(sb.spawn("warrior", 1, c - X * 20.0 + Z * (18.0 + rc * 0.65), 0, -Z))
		target_sid = sb.spawn("spearman", 1, c - X * 20.0 + X * (rc * 1.5) + Z * 6.0, 0, -X)
		foes.append(target_sid)
		sec = 30.0
	await pframes(20)
	if sc == "c" or sc == "d":
		# Чужие стоят (геометрия сцены держится); в сетке ядра — sync_row
		for f in _alive(foes):
			(f as Unit).set_tick(false)
			(f as Unit).sync_row()
	elif sc == "a":
		# Красные идут навстречу — каждому ближайший наш копейщик
		var ml: Array = _alive(melee)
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
	var sm = main.selection_manager
	var diag = _Diag.new()
	for a in _alive(arch):
		diag.archers.append(a)
	# Окно молчания — перезарядка + 2.5 с (у лука 3 с: «4 с» ловило саму перезарядку)
	diag.silent_ms = int((diag.archers[0] as Unit).attack_cooldown * 1000.0) + 2500
	var men: Array = _alive(melee + arch) if sc != "c" else _alive(arch)
	sm.selected_units = men
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)
	var tgt_unit: Unit = null
	if sc == "c":
		var ta: Array = _alive([target_sid])
		tgt_unit = ta[ta.size() / 2]
		for u in men:
			(u as Unit).command_attack(tgt_unit, true, true, true)
	else:
		sm.order_at_world(dest, true)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	var a0: Array = _alive(arch)
	print("\n═════ %s: лучников %d, дальность %.1f м, перезарядка %.2f с, залп %s ═════" % [
		title, a0.size(), (a0[0] as Unit).attack_range, (a0[0] as Unit).attack_cooldown,
		str(GameManager.squad_volley_mode(int(arch[0])))])
	var clump_max := 0.0
	var clump_pairs := 0.0
	var frames_n: int = int(sec * 60.0)
	var f := 0
	while f < frames_n:
		await get_tree().physics_frame
		f += 1
		if f % 30 != 0:
			continue
		var fa: Array = _foes_now()
		var bl: Array = _blds_now()
		if sc == "c":
			# Под кликом «враг в дальности» — только указанный отряд: ближний
			# стрелки обязаны пропускать, а к цели — подходить
			fa = fa.filter(func(e): return (e as Unit).squad_id == target_sid)
			for a in _alive(arch):
				var at = (a as Unit).attack_target
				if at != null and is_instance_valid(at) and at is Unit and (at as Unit).squad_id != target_sid:
					var k: String = String((a as Unit).get("dbg_src")).substr(0, 90)
					_wrong_src[k] = int(_wrong_src.get(k, 0)) + 1
		diag.sample(fa, bl)
		var cl: Vector2 = _clump(arch)
		if f > 600:
			clump_max = maxf(clump_max, cl.x)
			clump_pairs = maxf(clump_pairs, cl.y)
		if f % 600 == 0:
			_pair_log = 0
		if f % 300 == 0:
			var st := {}
			for a in _alive(arch):
				var k: String = _Diag.state_name((a as Unit).state)
				st[k] = int(st.get(k, 0)) + 1
			print("  %4.0f с | лучников %s | доля стрелявших %.0f %% | эпизодов молчания %d | выстрелов %d (по постройкам %d) | чужих в каше %.0f %%, пар ближе 3 м %d | врагов %d, построек %d" % [
				float(f) / 60.0, str(st), diag.fired_frac() * 100.0, diag.episodes, diag.shots_total, diag.shots_bld,
				cl.x * 100.0, int(cl.y), fa.size(), bl.size()])
		if _alive(arch).is_empty():
			break
		if sc != "c" and fa.is_empty() and bl.is_empty():
			print("  %4.0f с: врагов и построек не осталось" % (float(f) / 60.0))
			break
	diag.report("учёт %s" % sc.to_upper())
	var tag: String = sc.to_upper()
	var na: int = maxi(diag.archers.size(), 1)
	verdict("%s1 при враге в дальности стреляли за окно (перезарядка + 2.5 с) ≥ 75 %% стрелко-тактов" % tag, diag.fired_frac() >= 0.75,
		"%.0f %% из %d" % [diag.fired_frac() * 100.0, diag.can_samples])
	verdict("%s2 эпизодов молчания > перезарядки + 2.5 с при враге в дальности ≤ 10 %% стрелков" % tag,
		float(diag.episodes) <= float(na) * 0.10, "%d эпизодов на %d стрелков" % [diag.episodes, na])
	verdict("%s3 никто не молчит дольше 10 с при враге в дальности" % tag, diag.max_silent_ms <= 10000,
		"наибольшее %.1f с" % (float(diag.max_silent_ms) * 0.001))
	if sc == "b":
		verdict("B4 по постройкам выстрелов ≥ 1 на стрелка (постройки сносит и пехота)", diag.shots_bld >= na,
			"%d на %d стрелков" % [diag.shots_bld, na])
	if sc == "d":
		verdict("D4 по постройкам стреляли (защитники — первыми, но и стены бьют)", diag.shots_bld >= na / 4,
			"%d на %d стрелков" % [diag.shots_bld, na])
	if sc == "c":
		print("    чужая цель под кликом, источники: ", _wrong_src)
		var at_t: int = int(diag.shots_at_sid.get(target_sid, 0))
		var tot: int = maxi(diag.shots_total, 1)
		verdict("C4 выстрелы в указанный отряд ≥ 85 %", float(at_t) >= float(tot) * 0.85,
			"%d из %d" % [at_t, diag.shots_total])
		verdict("C5 по цели выстрелов ≥ 3 на стрелка", at_t >= na * 3, "%d на %d" % [at_t, na])
	if sc == "a" or sc == "b" or sc == "d":
		print("  остановок «в очереди» %d, линий позади %d, вбок %d" % [Unit.archer_queue_stops, main.selection_manager._squad_cmd().line_behind, main.selection_manager._squad_cmd().line_side])
		verdict("%s5 отряды лучников не слиплись: чужих в каше ≤ 20 %%, центров ближе 3 м — нет" % tag,
			clump_max <= 0.20 and clump_pairs < 1.0, "чужих до %.0f %%, пар %d" % [clump_max * 100.0, int(clump_pairs)])
