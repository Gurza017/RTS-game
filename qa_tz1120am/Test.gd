extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_TZ1120AM — «Move через атаку» (ТЗ 20.11.2026, четвёртое письмо, п. 5).
## Песочница (sandbox_force), headless. Блоки по подпунктам письма:
##   A (а) лучники и пехота под [A] не уходят НАЗАД добивать бегущих в панике
##         (ручка am_no_panic_chase): пехота упирается в красных, те ломаются
##         (_start_panic — разбегаются во все стороны, часть — за спину), отряды
##         идут к своей точке. Меряется откат центра назад от лучшего продвижения.
##   B (б) отряд вступает целиком: два отряда [A] на красных; «задняя колбаса» —
##         доля живых, стоящих дальше BACK_M от ближайшего чужого и не идущих,
##         пока свои рубятся; «метания» — смены знака хода по курсу у бойца.
##   C (в) [A] снимает «Защиту» (ручка am_drop_defense — РАЗВОРОТ 31.10): отряд
##         в «Защите» после клика [A] в «вольно», по прибытии стойка не
##         возвращается; без ручки — прежнее (стойка держится).
##   D (г) кнопка [A] панели команд горит, пока команда выполняется (ручка
##         am_button_live): после клика и до прибытия — «A», после — нет.
##   E (д) застревание у золота: куча крупных кусков руды (стволы реестра) в
##         середине разметки точки [A]; через 30 с никто не «бежит на месте»
##         (жалоба не воспроизведена: ни здесь, ни на сейве — зонд Probe).
## Запуск: godot --headless --path . res://qa_tz1120am/Test.tscn [-- only=a|b|c|d|e knob=имя:0]

const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

var main = null
var sb = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _only := ""

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("only="):
			_only = s.substr(5)
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 900 с")
		verdict("Z сторож", false)
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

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
	print("\n═════ ИТОГ qa_tz1120am: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	Engine.remove_meta("sandbox_force")
	get_tree().quit()

func _alive(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _alive_fac(fac: int) -> Array:
	var out: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			out.append(u)
	return out

func _wipe() -> void:
	for fac in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]:
		for u in _alive_fac(fac):
			if (u as Unit).stat_id != &"worker":
				(u as Unit).take_damage(1e12)
	await pframes(40)

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3.INF if c == Vector2.INF else Vector3(c.x, 0.0, c.y)

func _select(sids: Array) -> void:
	var sm = main.selection_manager
	var men: Array = []
	for s in sids:
		men.append_array(_alive(int(s)))
	sm.selected_units = men
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)

func _am(sids: Array, dest: Vector3) -> void:
	await _select(sids)
	var sm = main.selection_manager
	sm.order_at_world(dest, true)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	sb = main.get("dev_sandbox")
	if sb == null:
		verdict("0 песочница поднялась", false)
		_finish()
		return
	sb.set("_right_faction", Constants.FACTION_ENEMY)
	# Дикие и ИИ — не мешают
	print("  ручки: am_no_panic_chase=%s am_drop_defense=%s am_button_live=%s " % [
		str(_Opt.am_no_panic_chase), str(_Opt.am_drop_defense), str(_Opt.am_button_live) ])
	if _only == "" or _only.contains("a"):
		await _block_a()
		await _wipe()
	if _only == "" or _only.contains("w"):
		await _block_a_watch()
		await _wipe()
	if _only == "" or _only.contains("b"):
		await _block_b()
		await _wipe()
	if _only == "" or _only.contains("c"):
		await _block_c()
		await _wipe()
	if _only == "" or _only.contains("d"):
		await _block_d()
		await _wipe()
	if _only == "" or _only.contains("e"):
		await _block_e()
		await _wipe()
	_finish()

# ─────────────────────────────────────────────────────────────────────────────
# A. БЕГУЩИЕ ПОД БЕЛЫМ ФЛАГОМ — НЕ ПОВОД ИДТИ НАЗАД
# ─────────────────────────────────────────────────────────────────────────────
func _block_a() -> void:
	print("\n═════ A (а): бегущие в панике за спиной [A] ═════")
	var c: Vector3 = sb.center
	c.y = 0.0
	var fx := Vector3(1, 0, 0)
	var sp: int = sb.spawn("spearman", 0, c + Vector3(-30, 0, 0), 30, fx)
	var ar: int = sb.spawn("archer", 0, c + Vector3(-42, 0, 0), 30, fx)
	var red: int = sb.spawn("warrior", 1, c + Vector3(-12, 0, 0), 24, -fx)
	await pframes(30)
	var dest := c + Vector3(30, 0, 0)
	await _am([sp, ar], dest)
	var sc = main.selection_manager.squad_commander()
	var ps0: int = int(sc.get("panic_skips")) if "panic_skips" in sc else 0
	var best_ar := -INF
	var back_ar := 0.0
	var best_sp := -INF
	var back_sp := 0.0
	var panicked := false
	var t := 0.0
	var t_arr := -1.0
	var shots := 0
	while t < 75.0:
		await pframes(15)
		t += 0.25
		var reds: Array = _alive(red)
		if not panicked:
			var contact := false
			for m in _alive(sp):
				var tt = (m as Unit).attack_target
				if tt != null and is_instance_valid(tt) and (m as Unit).state == Unit.State.ATTACKING \
						and (m as Unit).global_position.distance_to((tt as Node3D).global_position) < 3.0:
					contact = true
					break
			if contact or t > 25.0:
				await pframes(60)
				t += 1.0
				GameManager._start_panic(red)
				panicked = true
				print("  t=%.1f с: красные сломались (паника), живых %d" % [t, _alive(red).size()])
				continue
		var ca: Vector3 = _centre(ar)
		var cs: Vector3 = _centre(sp)
		if ca != Vector3.INF and panicked:
			best_ar = maxf(best_ar, ca.x)
			back_ar = maxf(back_ar, best_ar - ca.x)
		if cs != Vector3.INF and panicked:
			best_sp = maxf(best_sp, cs.x)
			back_sp = maxf(back_sp, best_sp - cs.x)
		if panicked and t_arr < 0.0 and not sc.is_attack_moving(ar) and not sc.is_attack_moving(sp):
			t_arr = t
			break
	var ca2: Vector3 = _centre(ar)
	var dd: float = 999.0 if ca2 == Vector3.INF else Vector2(ca2.x - dest.x, ca2.z - dest.z).length()
	print("  откат назад после паники: лучники %.1f м, копейщики %.1f м; дошли за %.1f с (лучники в %.1f м от точки); отказов «бегущий» %d" % [
		back_ar, back_sp, t_arr, dd, (int(sc.get("panic_skips")) if "panic_skips" in sc else 0) - ps0])
	verdict("A1 лучники не уходят назад за бегущими (откат ≤ 4 м)", back_ar <= 4.0, "%.1f м" % back_ar)
	verdict("A2 копейщики не уходят назад за бегущими (откат ≤ 6 м)", back_sp <= 6.0, "%.1f м" % back_sp)
	verdict("A3 марш [A] закончен у точки (лучники ≤ 16 м)", t_arr > 0.0 and dd <= 16.0, "t=%.1f, %.1f м" % [t_arr, dd])

## A-тыл: красные зашли лучникам в спину и рубят их; ломаются и бегут ПРОЧЬ —
## то есть ещё дальше назад. Игрок в тот же миг даёт [A] вперёд лучникам и
## копейщикам. Меряется, насколько лучники ушли НАЗАД (против курса) от места
## клика — «пошли добивать бегущих под белым флагом вместо движения по приказу»
func _block_a_watch() -> void:
	print("\n═════ A-тыл: красные в спине лучников ломаются, [A] вперёд ═════")
	var c: Vector3 = sb.center
	c.y = 0.0
	var fx := Vector3(1, 0, 0)
	var sp: int = sb.spawn("spearman", 0, c + Vector3(-18, 0, 0), 30, fx)
	var ar: int = sb.spawn("archer", 0, c + Vector3(-30, 0, 0), 30, fx)
	var red: int = sb.spawn("warrior", 1, c + Vector3(-42, 0, 0), 20, fx)
	await pframes(30)
	for r in _alive(red):
		(r as Unit).command_attack(_alive(ar)[0], true)
	var t := 0.0
	while t < 20.0:
		await pframes(15)
		t += 0.25
		var hit := 0
		for r in _alive(red):
			var tt = (r as Unit).attack_target
			if tt != null and is_instance_valid(tt) \
					and (r as Unit).global_position.distance_to((tt as Node3D).global_position) < 2.5:
				hit += 1
		if hit >= 4:
			break
	await pframes(60)
	GameManager._start_panic(red)
	await pframes(4)
	var spot: Vector3 = _centre(ar)
	await _am([sp, ar], c + Vector3(40, 0, 0))
	print("  t=%.1f с: красные сломались (живых %d), [A] вперёд; лучники у (%.1f, %.1f)" % [t, _alive(red).size(), spot.x, spot.z])
	var sc = main.selection_manager.squad_commander()
	var back := 0.0
	var best := spot.x
	var tt2 := 0.0
	while tt2 < 30.0:
		await pframes(15)
		tt2 += 0.25
		var ca: Vector3 = _centre(ar)
		if ca == Vector3.INF:
			continue
		back = maxf(back, spot.x - ca.x)
		best = maxf(best, ca.x)
		if int(tt2 * 4.0) % 12 == 0:
			var rd: Array = _alive(red)
			var rc := Vector3.ZERO
			for r in rd:
				rc += (r as Unit).global_position
			if not rd.is_empty():
				rc /= float(rd.size())
			var pk := 0
			for m in _alive(ar):
				var tq = (m as Unit).attack_target
				if tq != null and is_instance_valid(tq) and tq is Unit and (tq as Unit).is_panicked():
					pk += 1
			print("    +%.0f с: лучники (%.1f, %.1f), красные %d у (%.1f, %.1f), лучников с бегущим в цели %d; [A] %s" % [
				tt2, ca.x, ca.z, rd.size(), rc.x, rc.z, pk, str(sc.is_attack_moving(ar))])
	print("  за 30 с после [A] лучники отошли назад на %.1f м, продвинулись вперёд на %.1f м" % [back, best - spot.x])
	verdict("A4 лучники не уходят назад за бегущими (назад ≤ 3 м)", back <= 3.0, "%.1f м" % back)
	verdict("A5 лучники идут по приказу (вперёд ≥ 20 м за 30 с)", best - spot.x >= 20.0, "%.1f м" % (best - spot.x))

# ─────────────────────────────────────────────────────────────────────────────
# B. ОТРЯД ВСТУПАЕТ ЦЕЛИКОМ: «ЗАДНЯЯ КОЛБАСА» И МЕТАНИЯ
# ─────────────────────────────────────────────────────────────────────────────
func _block_b() -> void:
	print("\n═════ B (б): отряд вступает целиком ═════")
	var c: Vector3 = sb.center
	c.y = 0.0
	var fx := Vector3(1, 0, 0)
	var s1: int = sb.spawn("spearman", 0, c + Vector3(-36, 0, -7), 30, fx)
	var s2: int = sb.spawn("warrior", 0, c + Vector3(-36, 0, 7), 30, fx)
	var r1: int = sb.spawn("spearman", 1, c + Vector3(-4, 0, -6), 30, -fx)
	var r2: int = sb.spawn("warrior", 1, c + Vector3(-4, 0, 8), 30, -fx)
	await pframes(30)
	await _am([s1, s2], c + Vector3(40, 0, 0))
	var mine: Array = [s1, s2]
	var foes: Array = [r1, r2]
	var t := 0.0
	var tail_max := 0.0
	var tail_sum := 0.0
	var tail_n := 0
	var flips: Dictionary = {}       # iid -> [last_sign, count, last_x]
	var flip_men := 0
	while t < 60.0:
		await pframes(15)
		t += 0.25
		var fl: Array = []
		for f in foes:
			fl.append_array(_alive(int(f)))
		if fl.is_empty():
			break
		var fighting := false
		var men: Array = []
		for s in mine:
			men.append_array(_alive(int(s)))
		for m in men:
			var u := m as Unit
			var tt = u.attack_target
			if u.state == Unit.State.ATTACKING and tt != null and is_instance_valid(tt) \
					and u.global_position.distance_to((tt as Node3D).global_position) <= u.attack_range + 1.0:
				fighting = true
				break
		var tail := 0
		for m in men:
			var u := m as Unit
			var p: Vector3 = u.global_position
			var bd := INF
			for f in fl:
				bd = minf(bd, Vector2((f as Unit).global_position.x - p.x, (f as Unit).global_position.z - p.z).length())
			if fighting and bd > 9.0 and u.state != Unit.State.MOVING:
				tail += 1
			# Метания: смена знака хода по оси X (курс) с шагом > 0.15 м за 0.25 с
			var iid: int = u.get_instance_id()
			var rec: Variant = flips.get(iid)
			if rec == null:
				flips[iid] = [0, 0, p.x]
			else:
				var dx: float = p.x - float(rec[2])
				var sg: int = 1 if dx > 0.15 else (-1 if dx < -0.15 else 0)
				if sg != 0:
					if int(rec[0]) != 0 and sg != int(rec[0]):
						rec[1] = int(rec[1]) + 1
					rec[0] = sg
				rec[2] = p.x
		if fighting and not men.is_empty():
			var fr: float = float(tail) / float(men.size())
			tail_max = maxf(tail_max, fr)
			tail_sum += fr
			tail_n += 1
	for k in flips:
		if int((flips[k] as Array)[1]) >= 4:
			flip_men += 1
	var tail_avg: float = tail_sum / maxf(float(tail_n), 1.0)
	print("  бой %.1f с: «стоят в тылу без дела» сред %.0f %% / макс %.0f %%; метались (≥ 4 разворотов по курсу) %d из %d" % [
		float(tail_n) * 0.25, tail_avg * 100.0, tail_max * 100.0, flip_men, flips.size()])
	verdict("B1 «задняя колбаса»: стоящих без дела в тылу в среднем ≤ 15 %", tail_avg <= 0.15, "%.0f %%" % (tail_avg * 100.0))
	var _cmd_b2 = main.selection_manager._squad_cmd() if main.selection_manager.has_method("_squad_cmd") else null
	print("  B: вписываний [A] по потерянным (am_lost_fit) %s" % (str(_cmd_b2.lost_fits) if _cmd_b2 != null else "?"))
	verdict("B2 метания: метавшихся ≤ 10 % бойцов", float(flip_men) <= 0.10 * float(maxi(flips.size(), 1)), "%d из %d" % [flip_men, flips.size()])

# ─────────────────────────────────────────────────────────────────────────────
# C. [A] СНИМАЕТ «ЗАЩИТУ»
# ─────────────────────────────────────────────────────────────────────────────
func _block_c() -> void:
	print("\n═════ C (в): [A] снимает «Защиту» (am_drop_defense=%s) ═════" % str(_Opt.am_drop_defense))
	var c: Vector3 = sb.center
	c.y = 0.0
	var fx := Vector3(1, 0, 0)
	var sp: int = sb.spawn("spearman", 0, c + Vector3(-30, 0, 0), 30, fx)
	await pframes(20)
	await _select([sp])
	main.selection_manager.squad_commander().stand_ground(main.selection_manager)
	await pframes(10)
	var st0: String = String((_alive(sp)[0] as Unit).stance)
	await _am([sp], c + Vector3(0, 0, 0))
	await pframes(10)
	var def_n := 0
	for m in _alive(sp):
		if String((m as Unit).stance) == _UCfg.STANCE_DEFENSE:
			def_n += 1
	var sc = main.selection_manager.squad_commander()
	var t := 0.0
	while t < 40.0 and sc.is_attack_moving(sp):
		await pframes(15)
		t += 0.25
	var def_after := 0
	for m in _alive(sp):
		if String((m as Unit).stance) == _UCfg.STANCE_DEFENSE:
			def_after += 1
	print("  стойка до [A] «%s»; в «Защите» после клика %d из %d, после прибытия (%.1f с) %d" % [st0, def_n, _alive(sp).size(), t, def_after])
	verdict("C0 отряд стоял в «Защите» до [A]", st0 == _UCfg.STANCE_DEFENSE)
	if _Opt.am_drop_defense:
		verdict("C1 после клика [A] в «Защите» никого", def_n == 0, "%d" % def_n)
		# ТЗ 21.11.2026 вечер (am_defense_return — РАЗВОРОТ 20.11): по прибытии «Защита» возвращается
		if _Opt.am_defense_return:
			verdict("C2 по прибытии «Защита» вернулась (am_defense_return)", def_after == _alive(sp).size() and def_after > 0, "%d из %d" % [def_after, _alive(sp).size()])
		else:
			verdict("C2 по прибытии «Защита» не возвращается", def_after == 0, "%d" % def_after)
	else:
		verdict("C1 (ручка снята) стойка «Защита» держится на марше", def_n == _alive(sp).size(), "%d" % def_n)

# ─────────────────────────────────────────────────────────────────────────────
# D. КНОПКА [A] ГОРИТ, ПОКА КОМАНДА ВЫПОЛНЯЕТСЯ
# ─────────────────────────────────────────────────────────────────────────────
func _block_d() -> void:
	print("\n═════ D (г): кнопка [A] на панели (am_button_live=%s) ═════" % str(_Opt.am_button_live))
	var hud = main.get("hud")
	if hud == null:
		verdict("D0 HUD есть", false)
		return
	var c: Vector3 = sb.center
	c.y = 0.0
	var sp: int = sb.spawn("spearman", 0, c + Vector3(-30, 0, 0), 30, Vector3(1, 0, 0))
	await pframes(20)
	await _select([sp])
	# Панель строится по выделению (как клик игрока)
	if hud.has_method("show_units"):
		pass
	await _am([sp], c + Vector3(15, 0, 0))
	var sc = main.selection_manager.squad_commander()
	var lit_during := 0
	var samples := 0
	var t := 0.0
	while t < 40.0 and sc.is_attack_moving(sp):
		await pframes(15)
		t += 0.25
		if t < 0.6:
			continue
		samples += 1
		if _btn_lit(hud):
			lit_during += 1
	await pframes(40)
	await get_tree().create_timer(0.4, true, false, true).timeout
	await pframes(5)
	var after: String = "A" if _btn_lit(hud) else "не A"
	print("  на марше горела «A» в %d из %d замеров; после прибытия горит «%s»; перекрасок %d" % [
		lit_during, samples, after, int(hud.get("scmd_live_repaints"))])
	if not _Opt.am_button_live:
		verdict("D1 (ручка снята) печать: кнопка горела %d из %d" % [lit_during, samples], true)
	else:
		verdict("D1 на марше [A] кнопка горит (≥ 90 % замеров)", samples > 0 and lit_during >= int(0.9 * samples), "%d/%d" % [lit_during, samples])
		verdict("D2 после прибытия кнопка [A] гаснет", after != "A", after)

# ─────────────────────────────────────────────────────────────────────────────
# E. ЗАСТРЕВАНИЕ У ЗОЛОТА
# ─────────────────────────────────────────────────────────────────────────────
func _block_e() -> void:
	print("\n═════ E (д): куча золота в разметке точки [A] ═════")
	var c: Vector3 = sb.center
	c.y = 0.0
	var fx := Vector3(1, 0, 0)
	var sp: int = sb.spawn("spearman", 0, c + Vector3(-30, 0, 0), 30, fx)
	await pframes(20)
	# Куча: 9 крупных кусков (как у ResourceNode: радиус 0.5 × 1.6) сеткой 1.3 м
	var pile := c + Vector3(10, 0, 0)
	var trunks: Array = []
	for ix in range(-1, 2):
		for iz in range(-1, 2):
			var p := pile + Vector3(ix * 1.3, 0, iz * 1.3)
			GameManager.register_trunk(p, 0.8)
			trunks.append(p)
	await _am([sp], pile)
	var sc = main.selection_manager.squad_commander()
	var t := 0.0
	var prev: Dictionary = {}
	while t < 30.0:
		await pframes(15)
		t += 0.25
	# Через 30 с: кто ещё идёт, не сдвинувшись, и кто далеко от своего места
	for m in _alive(sp):
		prev[(m as Unit).get_instance_id()] = (m as Unit).global_position
	await pframes(180)
	var run_in_place := 0
	var off_post := 0
	var in_pile := 0
	for m in _alive(sp):
		var u := m as Unit
		var p0: Vector3 = prev.get(u.get_instance_id(), u.global_position)
		var moved: float = Vector2(u.global_position.x - p0.x, u.global_position.z - p0.z).length()
		if u.state == Unit.State.MOVING and moved < 0.4:
			run_in_place += 1
		if Vector2(u.global_position.x - u.post_pos.x, u.global_position.z - u.post_pos.z).length() > 1.5:
			off_post += 1
		for tp in trunks:
			if Vector2(u.post_pos.x - (tp as Vector3).x, u.post_pos.z - (tp as Vector3).z).length() < 0.8 + 0.3:
				in_pile += 1
				break
	print("  через 33 с: бегут на месте %d, не на своём месте (> 1.5 м) %d, мест внутри кучи %d; [A] %s" % [
		run_in_place, off_post, in_pile, str(sc.is_attack_moving(sp))])
	verdict("E1 у кучи золота никто не бежит на месте", run_in_place == 0, "%d" % run_in_place)
	verdict("E3 режим [A] снят (дошли)", not sc.is_attack_moving(sp))
	for tp in trunks:
		GameManager.unregister_trunk(tp)

## Горит ли плитка [A] на панели отряда (метка "active" ставит HUD._paint_btn)
func _btn_lit(hud) -> bool:
	var btns: Variant = hud.get("_squad_cmd_btns")
	if btns == null:
		return false
	var b: Variant = (btns as Dictionary).get("A")
	if b == null or not is_instance_valid(b):
		return false
	return bool((b as Node).get_meta("active", false))
