extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ИНДИКАТОРЫ СОСТОЯНИЙ «!» И «?» (ТЗ 05.11.2026, второе письмо, п. 4)
## ═══════════════════════════════════════════════════════════════════════════
##   P  пул: узлов ровно POOL_SIZE, иконки 24×32;
##   A  паника: 12 копейщиков игрока против 60 гоблинов у крепости → срыв (сам
##      или, если за 4 с не сорвались, _start_panic) → в панике значка нет →
##      _end_panic → жёлтый «!» → держится всю дорогу в замок → вошли — снят;
##   B  застряли: приказ атаки игрока на врага в глубине леса-стены, дороги нет
##      (Unit._nav_dead_end) → красный «?» за ≤ 5 с;
##      приказ игрока на свободную точку → снят ≤ 1 с и не загорается снова;
##   D  ложного «?» нет: рубка 12 на 12 в поле и стоящий без приказа отряд;
##   C  тумблер выключен — ни одного значка при живых признаках;
##   E  белый «!» ошеломления (ТЗ 23.11.2026): у человека, гоблина и тролля
##      той же высоты, что у паники (PANIC_ICON_H, метры мира), и после
##      настоящего натиска конницы — крупный, один на отряд, без мелкого дубля.
## Логика без отсечки кадром (view_cull = false): headless-камера стенда не
## следит за отрядом. Время — физкадрами и игровыми часами.
## Запуск: godot --headless --path . res://qa_state_markers/Test.tscn

const _GS := preload("res://scripts/game_settings.gd")
const _SM := preload("res://scripts/fx/StateMarkers.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const F := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var sm = null
var _pass := 0
var _fail := 0
var _done := false
var _was: bool = true
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(420.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 420 с")
			_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	_GS._state_markers = _was
	print("\n═════ ИТОГ qa_state_markers: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit(1 if _fail > 0 else 0)

func _spawn(kind: String, at: Vector3, fac: int) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(kind: String, at: Vector3, n: int, fac: int, cols: int, step: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var out: Array = []
	for k in range(n):
		var u := _spawn(kind, at + Vector3(float(k % cols) * step, 0, float(k / cols) * step), fac)
		GameManager.add_to_squad(sid, u)
		out.append(u)
	return out

func _clear(at: Vector3, r: float) -> void:
	main._clear_trees(at, r)
	for g in ["all_units", "sheep"]:
		for u in get_tree().get_nodes_in_group(g):
			if is_instance_valid(u) and (u as Node3D).global_position.distance_to(at) < r:
				u.queue_free()

func _free(men: Array) -> void:
	for m in men:
		if m != null and is_instance_valid(m):
			m.queue_free()

func _sid(men: Array) -> int:
	for m in men:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			return (m as Unit).squad_id
	return 0

var _own_castle: Castle = null
## Крепость игрока: своя партии или поставленная стендом у якоря базы
func _castle() -> Castle:
	for b in get_tree().get_nodes_in_group(Constants.building_group(F)):
		if b is Castle and not (b as Castle).is_dead() and (b as Castle).is_stronghold():
			return b
	if _own_castle == null:
		var a: Vector3 = main.PLAYER_BASE_ANCHOR
		main._clear_trees(a, 14.0)
		_own_castle = Castle.new()
		_own_castle.faction = F
		main.world_add(_own_castle)
		_own_castle.global_position = Vector3(a.x, GameManager.get_terrain_height(a.x, a.z), a.z)
		print("  крепость игрока поставлена стендом в (%.0f, %.0f)" % [a.x, a.z])
	return _own_castle

func _run() -> void:
	_GS.load_view_settings()
	_was = _GS._state_markers
	_GS._state_markers = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	if main.fog != null:
		main.fog.enabled = false
	GameManager.pop_limit_enabled = false
	sm = GameManager.state_markers()
	verdict("P0 модуль заведён в start_game", sm != null)
	if sm == null:
		_finish()
		return
	sm.view_cull = false
	_castle()
	await pframes(10)
	print("\n═════ P. ПУЛ И ИКОНКИ ═════")
	verdict("P1 узлов ровно POOL_SIZE", sm.pool_nodes() == _SM.POOL_SIZE, "узлов %d" % sm.pool_nodes())
	var ta: Texture2D = _SM.alert_texture()
	var ts: Texture2D = _SM.stuck_texture()
	# ТЗ 11.11.2026: иконки сглажены (лист крупнее, кромка без лесенки) — доли 3:4, не меньше 24×32
	verdict("P2 иконки 3:4, не меньше 24×32, оба листа одного размера", ta.get_width() >= 24 and ta.get_width() * 4 == ta.get_height() * 3
		and ts.get_width() == ta.get_width() and ts.get_height() == ta.get_height(),
		"«!» %dx%d, «?» %dx%d" % [ta.get_width(), ta.get_height(), ts.get_width(), ts.get_height()])
	await _a_panic()
	await _b_stuck()
	await _d_no_false()
	await _c_toggle()
	await _e_shock()
	verdict("P3 пул не вырос", sm.pool_nodes() == _SM.POOL_SIZE, "узлов %d" % sm.pool_nodes())
	_finish()

# ═════════════════════════════════════════════════════════════════════════════
# A. ПАНИКА → «!» → ЗАМОК
# ═════════════════════════════════════════════════════════════════════════════
func _a_panic() -> void:
	print("\n═════ A. ПАНИКА И ПОХОД В ЗАМОК ═════")
	var cs: Castle = _castle()
	if cs == null:
		verdict("A0 у игрока есть крепость", false)
		return
	var cp: Vector3 = cs.global_position
	var out: Vector3 = Vector3(-cp.x, 0.0, -cp.z).normalized()
	var at: Vector3 = cp + out * 30.0
	_clear(at, 25.0)
	await pframes(5)
	var men: Array = _squad("spearman", at, 12, F, 4, 0.7)
	var gobs: Array = _squad("goblin_spearman", at + out * 3.5 - Vector3(3.0, 0, 0), 60, G, 10, 0.7)
	var sid: int = _sid(men)
	var t := 0
	while t < 240 and not GameManager.squad_panicked(sid):
		await pframes(5)
		t += 5
	var natural: bool = GameManager.squad_panicked(sid)
	if not natural and _sid(men) > 0:
		sid = _sid(men)
		GameManager._start_panic(sid)
		GameManager._drain_panic_queue(true)
	print("  срыв %s за %.1f с, живых %d" % ["сам" if natural else "вынужденный", float(t) / 60.0,
		GameManager.squads[sid]["members"].size() if GameManager.squads.has(sid) else 0])
	_free(gobs)
	await pframes(5)
	if not GameManager.squads.has(sid):
		verdict("A0 отряд жив после срыва", false)
		return
	sm.refresh_now()
	# РАЗВОРОТ (ТЗ 11.11.2026, четвёртое письмо): жёлтый «!» — паника и отход
	# к крепости; значок мигает (жёлтый ↔ белый), бойцы вспыхивают белым
	verdict("A1 в панике — жёлтый «!», мигает", GameManager.squad_panicked(sid) and sm.kind_of(sid) == _SM.KIND_ALERT and sm.pulsing(sid),
		"паника %s, значок %d, мигает %s, вспышек бойцам %d" % [str(GameManager.squad_panicked(sid)), sm.kind_of(sid), str(sm.pulsing(sid)), int(sm.panic_winks)])
	verdict("A1т подпись значка паники — «Паникует»", sm.tip_for(sid) == "Паникует", sm.tip_for(sid))
	# ТЗ 22.11.2026 (день), п. 6: гирлянда без рывков — доля белого у флага
	# ходит плавно (много промежуточных значений, шаг между замерами мал) и
	# доходит до белого и обратно до цвета стороны
	if preload("res://scripts/perf_config.gd").panic_garland_smooth and GameManager.squads.has(sid):
		var mids := {}
		var lo := 1.0
		var hi := 0.0
		var jump := 0.0
		var prev := -1.0
		var bn: Variant = GameManager.squads[sid].get("banner")
		var t_end: int = Time.get_ticks_msec() + 2400
		while Time.get_ticks_msec() < t_end:
			await get_tree().process_frame
			if bn == null or not is_instance_valid(bn) or (bn as MeshInstance3D).mesh == null:
				bn = GameManager.squads[sid].get("banner") if GameManager.squads.has(sid) else null
				continue
			var mat: Material = ((bn as MeshInstance3D).mesh as QuadMesh).material
			var w: Variant = (mat as ShaderMaterial).get_shader_parameter("mix_amt") if mat is ShaderMaterial else null
			if w == null:
				continue
			var wf: float = float(w)
			lo = minf(lo, wf)
			hi = maxf(hi, wf)
			if wf > 0.1 and wf < 0.9:
				mids[int(wf * 20.0)] = true
			if prev >= 0.0:
				jump = maxf(jump, absf(wf - prev))
			prev = wf
		verdict("A1г флаг паники переливается плавно: цвет стороны ↔ белый, ≥ 6 промежуточных ступеней, скачок ≤ 0.35",
			lo <= 0.05 and hi >= 0.95 and mids.size() >= 6 and jump <= 0.35,
			"мин %.2f, макс %.2f, промежуточных %d, наибольший скачок %.2f" % [lo, hi, mids.size(), jump])
	# Ступор сокращён: ждать 14 с бегства стенду незачем
	GameManager.squads[sid]["panic_until"] = Unit.game_ms() + 300
	t = 0
	# Ждать САМ _end_panic (такт морали), а не срок: squad_panicked судит по часам
	while t < 300 and int(GameManager.squads[sid].get("panic_until", 0)) != 0:
		await pframes(5)
		t += 5
	await pframes(10)
	sm.refresh_now()
	verdict("A2 паника прошла — жёлтый «!» остался и больше не мигает", not GameManager.squad_panicked(sid) and sm.kind_of(sid) == _SM.KIND_ALERT and not sm.pulsing(sid),
		"значок %d, очередь в замок %s" % [sm.kind_of(sid), str(GameManager.squad_in_heal_queue(sid))])
	verdict("A2т подпись жёлтого значка — «Отступает в замок для восстановления»", sm.tip_for(sid) == "Отступает в замок для восстановления", sm.tip_for(sid))
	# ТЗ 22.11.2026 (день), п. 6: «!» отхода — размера паники и без мигания
	if preload("res://scripts/perf_config.gd").retreat_alert_big:
		var sl: Variant = sm._by_key.get(sid)
		var hgt := 0.0
		var amin := 1.0
		var amax := 0.0
		if sl != null:
			var spr: Sprite3D = sl.spr
			hgt = spr.pixel_size * float(spr.texture.get_height())
			# Проявление (fade-in) значка разрешено; мигание — это СПАД яркости
			var pa := -1.0
			var t_end2: int = Time.get_ticks_msec() + 2000
			while Time.get_ticks_msec() < t_end2:
				await get_tree().process_frame
				var a: float = spr.modulate.a
				if pa >= 0.0:
					amin = minf(amin, a - pa)   # наибольший спад (отрицательный)
				pa = a
			amax = pa
		verdict("A2р «!» отхода высотой как у паники (%.2f м) и не мигает" % _SM.PANIC_ICON_H,
			absf(hgt - _SM.PANIC_ICON_H) < 0.01 and amin > -0.02 and amax > 0.95,
			"высота %.2f м, наибольший спад яркости %.2f, итог %.2f" % [hgt, minf(amin, 0.0), amax])
	# Дорога в замок: значок держится, пока хоть кто-то снаружи
	var samples := 0
	var lit := 0
	var inside := false
	t = 0
	while t < 60 * 90:
		await pframes(15)
		t += 15
		if not GameManager.squads.has(sid):
			break
		var all_in := true
		for m in GameManager.squads[sid]["members"]:
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
				all_in = false
		if all_in:
			inside = true
			break
		samples += 1
		if sm.kind_of(sid) == _SM.KIND_ALERT:
			lit += 1
	verdict("A3 «!» горит всю дорогу в замок (≥ 95 %% замеров)", samples > 0 and lit * 100 >= samples * 95,
		"горел %d из %d замеров за %.1f с" % [lit, samples, float(t) / 60.0])
	verdict("A4 отряд вошёл в гарнизон", inside, "за %.1f с" % (float(t) / 60.0))
	await pframes(20)
	verdict("A5 вошёл — «!» снят", sm.kind_of(sid) == 0 and (not GameManager.squads.has(sid) or GameManager.squads[sid].get("alert_ms") == null),
		"значок %d" % sm.kind_of(sid))
	cs.release_garrison(sid)
	await pframes(30)
	sm.refresh_now()
	verdict("A6 вышел из лазарета — значка нет", sm.kind_of(sid) == 0, "значок %d" % sm.kind_of(sid))
	_free(men)
	await pframes(10)

# ═════════════════════════════════════════════════════════════════════════════
# B. ЗАСТРЯЛИ → «?» → НОВЫЙ ПРИКАЗ
# ═════════════════════════════════════════════════════════════════════════════
## Глубокая клетка леса-стены (непроходимо в точке и в 2.5/5/7 м в восемь
## сторон) и площадка у самой кромки массива — «перед непроходимым»
func _forest_case(skip: Array) -> Array:
	var lim: float = 230.0
	var x := -lim
	while x <= lim:
		var z := -lim
		while z <= lim:
			var ok := GameManager.is_cliff(x, z)
			if ok:
				# Лес и в 7 м во все стороны: до цели недостаёт любое оружие ближнего боя
				for rr0 in [2.5, 5.0, 7.0]:
					for k0 in range(8):
						var a0: float = TAU * float(k0) / 8.0
						if not GameManager.is_cliff(x + cos(a0) * rr0, z + sin(a0) * rr0):
							ok = false
			for sk in skip:
				if Vector2(x - (sk as Vector3).x, z - (sk as Vector3).z).length() < 40.0:
					ok = false
			if ok:
				# Площадка — первая проходимая точка луча от клетки наружу (кромка
				# массива), с 2 м свободы по сторонам и за спиной
				for k in range(16):
					var ang: float = TAU * float(k) / 16.0
					var dir := Vector3(cos(ang), 0.0, sin(ang))
					var rr: float = 7.5
					while rr < 16.0:
						var q := Vector3(x, 0.0, z) + dir * rr
						if GameManager.is_passable(q.x, q.z):
							var free := true
							var side := Vector3(-dir.z, 0.0, dir.x)
							for dd in [Vector3.ZERO, side * 2.0, -side * 2.0, dir * 2.0, dir * 4.0]:
								var w: Vector3 = q + (dd as Vector3) + dir * 1.0
								if not GameManager.is_passable(w.x, w.z) or GameManager.is_water(w.x, w.z):
									free = false
							if free:
								return [Vector3(x, 0, z), q + dir * 1.5, dir]
							break
						rr += 0.5
			z += 4.0
		x += 4.0
	return []

func _b_stuck() -> void:
	print("
═════ B. ЦЕЛЬ В ГЛУБИНЕ ЛЕСА: ДОРОГИ НЕТ ═════")
	# Сцена зависит от карты: игра может вести отряд в длинный обход массива —
	# тогда он не застрял и «?» ему не положен. Такая попытка не судится,
	# берётся другая клетка (до трёх)
	var skip: Array = []
	for _k in range(3):
		var fc: Array = _forest_case(skip)
		if fc.is_empty():
			break
		skip.append(fc[0])
		if await _b_try(fc):
			return
	verdict("B0 нашлась сцена застревания у глубокой клетки леса", false)

## true — сцена сложилась и рассужена; false — отряд ушёл в обход, судить нечего
func _b_try(fc: Array) -> bool:
	var deep: Vector3 = fc[0]
	var at: Vector3 = fc[1]
	print("  лес (%.0f, %.0f), площадка (%.0f, %.0f)" % [deep.x, deep.z, at.x, at.z])
	for u0 in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(u0) and (u0 as Node3D).global_position.distance_to(at) < 30.0:
			u0.queue_free()
	await pframes(5)
	# Цель — замороженный враг в глубине массива; вынос из непроходимого
	# (trap_sweep) на время блока снят, иначе цель сама выйдет к опушке
	var trap_was: bool = _Opt.trap_sweep
	_Opt.trap_sweep = false
	var foe := _spawn("goblin_spearman", deep, G)
	var fsid: int = GameManager.new_squad(G, "goblin_spearman")
	GameManager.add_to_squad(fsid, foe)
	foe.set_tick(false)
	var men: Array = _squad("spearman", at - Vector3(1.0, 0, 1.0), 12, F, 4, 0.7)
	var sid: int = _sid(men)
	await pframes(10)
	# Как ПКМ игрока: приказ с замком цели (без замка исчерпанный приказ
	# снимается сам, и отряд встаёт — это уже другая сцена)
	for m in men:
		(m as Unit).command_attack(foe, true, false, true)
	# Срок судится от того, как отряд ПЕРЕСТАЛ ПРОДВИГАТЬСЯ (центр за 1 с
	# сдвинулся меньше 0.5 м): игра ведёт его в обход к ближайшей досягаемой
	# точке у цели, и это честный ход, а не застревание
	var t := 0
	var lit_t := -1.0
	var stop_t := -1.0
	var hist: Array = []
	var marks0: int = int(sm.stall_marks)
	while t < 60 * 15:
		await pframes(5)
		t += 5
		var cc: Vector2 = GameManager.squad_centre_xz(sid)
		hist.append(cc)
		if stop_t < 0.0 and hist.size() > 12 and cc.distance_to(hist[hist.size() - 13]) < 0.5:
			stop_t = float(t) / 60.0
		if sm.kind_of(sid) == _SM.KIND_STUCK:
			lit_t = float(t) / 60.0
			break
		if t % 60 == 0:
			var u0: Unit = men[0]
			print("    %.1f с: центр (%.1f, %.1f), боец 0 — состояние %d, до цели %.1f, до точки %.1f м" % [float(t) / 60.0,
				cc.x, cc.y, int(u0.state), u0.global_position.distance_to(foe.global_position),
				_SM._goal_gap(GameManager.squads[sid])])
	if stop_t < 0.0 and lit_t < 0.0:
		print("  отряд 15 с идёт в обход массива — не застрял, сцена не судится")
		_Opt.trap_sweep = trap_was
		_free(men)
		_free([foe])
		await pframes(10)
		return false
	# Не встал вовсе (ползёт вдоль опушки) — довольно того, что «?» загорелся
	var late: float = lit_t - stop_t if stop_t >= 0.0 else 0.0
	verdict("B1 дороги к цели нет — красный «?» за ≤ 5 с после остановки", lit_t >= 0.0 and late <= 5.0,
		"встал %s с, загорелся %s с, источник: %s" % [("%.2f" % stop_t) if stop_t >= 0.0 else "—",
			("%.2f" % lit_t) if lit_t >= 0.0 else "—", "стойло" if int(sm.stall_marks) > marks0 else "событие"])
	# Новый приказ игрока на свободную точку
	var back: Vector3 = at + (fc[2] as Vector3) * 2.5
	for m in men:
		(m as Unit).command_move(back, false, Vector3.ZERO, false, true)
	var off_t := -1.0
	t = 0
	while t < 60 * 2:
		await pframes(3)
		t += 3
		if sm.kind_of(sid) == 0:
			off_t = float(t) / 60.0
			break
	verdict("B2 новый приказ — «?» снят ≤ 1 с", off_t >= 0.0 and off_t <= 1.0,
		"снят за %s с" % (("%.2f" % off_t) if off_t >= 0.0 else "—"))
	var relit := false
	var marks1: int = int(sm.stall_marks)
	t = 0
	while t < 60 * 4:
		await pframes(10)
		t += 10
		if sm.kind_of(sid) != 0:
			relit = true
	verdict("B3 идут на свободную точку — «?» не загорается", not relit,
		"отметок стойла +%d" % (int(sm.stall_marks) - marks1))
	_Opt.trap_sweep = trap_was
	_free(men)
	_free([foe])
	await pframes(10)
	return true

# ═════════════════════════════════════════════════════════════════════════════
# D. ЛОЖНОГО «?» НЕТ: обычная рубка в поле и стоящий без приказа отряд
# ═════════════════════════════════════════════════════════════════════════════
func _d_no_false() -> void:
	print("
═════ D. РУБКА И ПОКОЙ — БЕЗ «?» ═════")
	var cs: Castle = _castle()
	var cp: Vector3 = cs.global_position if cs != null else Vector3.ZERO
	var out: Vector3 = Vector3(-cp.x, 0.0, -cp.z).normalized()
	var at: Vector3 = cp + out * 35.0 + Vector3(-out.z, 0.0, out.x) * 15.0
	_clear(at, 25.0)
	await pframes(5)
	var men: Array = _squad("spearman", at, 12, F, 4, 0.7)
	var gobs: Array = _squad("goblin_spearman", at + out * 8.0, 12, G, 4, 0.7)
	var idle: Array = _squad("spearman", at - out * 12.0, 8, F, 4, 0.7)
	var sid: int = _sid(men)
	var gid: int = _sid(gobs)
	var iid: int = _sid(idle)
	await pframes(5)
	var foe: Unit = gobs[0]
	for m in men:
		(m as Unit).command_attack(foe, true)
	var lit := 0
	var samples := 0
	var t := 0
	while t < 60 * 8:
		await pframes(15)
		t += 15
		samples += 1
		if sm.kind_of(sid) == _SM.KIND_STUCK or sm.kind_of(gid) == _SM.KIND_STUCK or sm.kind_of(iid) != 0:
			lit += 1
	verdict("D1 рубка 12 на 12 и стоящий отряд — «?» не горит ни разу", lit == 0, "горел в %d из %d замеров" % [lit, samples])
	_free(men)
	_free(gobs)
	_free(idle)
	await pframes(10)

# ═════════════════════════════════════════════════════════════════════════════
# C. ТУМБЛЕР
# ═════════════════════════════════════════════════════════════════════════════
func _c_toggle() -> void:
	print("\n═════ C. ТУМБЛЕР ВЫКЛЮЧЕН ═════")
	var cs: Castle = _castle()
	var cp: Vector3 = cs.global_position if cs != null else Vector3.ZERO
	var at: Vector3 = cp + Vector3(-cp.x, 0.0, -cp.z).normalized() * 25.0
	var a: Array = _squad("spearman", at, 6, F, 3, 0.7)
	var b: Array = _squad("spearman", at + Vector3(8.0, 0, 0), 6, F, 3, 0.7)
	await pframes(10)
	var sa: int = _sid(a)
	var sb: int = _sid(b)
	GameManager.squads[sa]["no_control"] = true
	GameManager.squad_note_alert(sa)
	GameManager.squad_note_stuck(sb)
	sm.refresh_now()
	verdict("C0 включено — оба значка («!» и «?»)", sm.kind_of(sa) == _SM.KIND_ALERT and sm.kind_of(sb) == _SM.KIND_STUCK,
		"%d / %d" % [sm.kind_of(sa), sm.kind_of(sb)])
	verdict("C0т подпись красного «?» — «Растерян»", sm.tip_for(sb) == "Растерян", sm.tip_for(sb))
	# Постоянная пульсация «?»: яркость ходит и через секунды после появления
	var a_lo: float = 2.0
	var a_hi: float = -1.0
	# Окно 1.8 с — не меньше периода MARK_PULSE_SEC 1.5, и «?» подтверждается
	# событием каждый замер: стоящий отряд гасит «?» по покою через
	# STUCK_IDLE_MIN_MS 1 с (stuck_mark_idle_clear), и окно 0.4-1.4 с ловило
	# то фазу у дна, то угасание — «0.60 … 0.66» (мигающий вердикт, 23.11.2026)
	for _i in range(22):
		GameManager.squad_note_stuck(sb)
		await get_tree().create_timer(0.1).timeout
		var slp: Variant = sm._by_key.get(sb)
		if slp != null and _i >= 4:
			a_lo = minf(a_lo, slp.spr.modulate.a)
			a_hi = maxf(a_hi, slp.spr.modulate.a)
	verdict("C0п «?» пульсирует постоянно (яркость ходит, но не гаснет)", a_hi - a_lo >= 0.2 and a_lo >= 0.5, "%.2f … %.2f" % [a_lo, a_hi])
	GameManager.squad_note_stuck(sa)
	sm.refresh_now()
	verdict("C1 «?» приоритетнее «!»", sm.kind_of(sa) == _SM.KIND_STUCK, "значок %d" % sm.kind_of(sa))
	_GS._state_markers = false
	GameManager.squad_note_alert(sa)
	GameManager.squad_note_stuck(sb)
	sm.refresh_now()
	await pframes(5)
	verdict("C2 выключено — ни одного значка", sm.active_count() == 0, "значков %d" % sm.active_count())
	_GS._state_markers = true
	GameManager.squads[sa].erase("no_control")
	_free(a)
	_free(b)
	await pframes(5)

# ═════════════════════════════════════════════════════════════════════════════
# E. БЕЛЫЙ «!» ОДНОГО РАЗМЕРА (ТЗ 23.11.2026, п. 1)
# ═════════════════════════════════════════════════════════════════════════════
## Видимые слоты пула, рисующие БЕЛЫЙ «!» (лист паники или прежний мелкий), и их высоты
func _white_heights() -> Array:
	var out: Array = []
	for ch in sm.get_children():
		var spr := ch as Sprite3D
		if spr == null or not spr.visible or spr.texture == null:
			continue
		# Красный «!» ошеломления (shock_mark_red, ТЗ 25.11.2026) — копия белого листа
		if spr.texture == _SM.panic_round_texture() or spr.texture == _SM.alert_white_texture() or (_SM._tex_shock_red != null and spr.texture == _SM._tex_shock_red):
			out.append(spr.pixel_size * float(spr.texture.get_height()))
	return out

func _e_shock() -> void:
	print("\n═════ E. БЕЛЫЙ «!» ОШЕЛОМЛЕНИЯ — ОДНОГО РАЗМЕРА С ПАНИКОЙ ═════")
	_GS._state_markers = true
	var cs: Castle = _castle()
	var cp: Vector3 = cs.global_position if cs != null else Vector3.ZERO
	var out: Vector3 = Vector3(-cp.x, 0.0, -cp.z).normalized()
	var at: Vector3 = cp + out * 60.0
	_clear(at, 45.0)
	await pframes(5)
	# Синтетика: ошеломление у человека, гоблина и тролля — один и тот же признак отряда
	var kinds := [["spearman", F], ["goblin_spearman", G], ["troll", G]]
	var groups: Array = []
	var k := 0
	for kd in kinds:
		var n: int = 1 if String(kd[0]) == "troll" else 8
		var men: Array = _squad(String(kd[0]), at + Vector3(float(k) * 14.0 - 14.0, 0, 0), n, int(kd[1]), 4, 1.0)
		for m in men:
			(m as Unit).set_tick(false)
		groups.append(men)
		k += 1
	await pframes(5)
	var now: int = Unit.game_ms()
	var hs: Array = []
	for men in groups:
		var sid: int = _sid(men)
		GameManager.squads[sid]["shock_ms"] = now
		GameManager.squads[sid]["shock_until_ms"] = now + 4000
	sm.refresh_now()
	await get_tree().process_frame
	var ok_all := true
	var det := ""
	for i in range(groups.size()):
		var sid2: int = _sid(groups[i])
		var h: float = sm.icon_world_h(sid2)
		hs.append(h)
		det += "%s: вид %d, %.2f м; " % [kinds[i][0], sm.kind_of(sid2), h]
		if sm.kind_of(sid2) != _SM.KIND_SHOCK or absf(h - _SM.PANIC_ICON_H) > 0.01:
			ok_all = false
	verdict("E1 белый «!» ошеломления у человека, гоблина и тролля — %.2f м, как у паники" % _SM.PANIC_ICON_H, ok_all, det)
	var wh: Array = _white_heights()
	var small := 0
	for h2 in wh:
		if float(h2) < _SM.PANIC_ICON_H - 0.01:
			small += 1
	verdict("E2 мелких белых «!» в пуле нет", small == 0 and wh.size() >= 3, "белых %d, мелких %d" % [wh.size(), small])
	for men in groups:
		_free(men)
	await pframes(10)
	sm.refresh_now()
	# Настоящий натиск: 20 всадников игрока с разгона в 30 мечников красного
	var foe_at: Vector3 = at + Vector3(10.0, 0, 0)
	var foes: Array = _squad("warrior", foe_at, 30, Constants.FACTION_ENEMY, 6, 0.75)
	var cav: Array = _squad("horseman", foe_at + Vector3(-45.0, 0, 0), 20, F, 10, 1.0)
	var fsid: int = _sid(foes)
	await pframes(5)
	for m0 in cav:
		(m0 as Unit).command_attack(foes[15], true, true, true)
	var t := 0
	var seen_t: float = -1.0
	var max_dup := 0
	var shock_h: float = 0.0
	var smalls := 0
	var stuns0: int = Unit.stand_stuns
	while t < 60 * 25:
		await pframes(10)
		t += 10
		var sid_f: int = _sid(foes)
		if sid_f == 0:
			break
		fsid = sid_f
		var sq: Dictionary = GameManager.squads.get(fsid, {})
		if sm.kind_of(fsid) == _SM.KIND_SHOCK:
			if seen_t < 0.0:
				seen_t = float(t) / 60.0
			shock_h = sm.icon_world_h(fsid)
			var wh2: Array = _white_heights()
			max_dup = maxi(max_dup, wh2.size())
			for h3 in wh2:
				if float(h3) < _SM.PANIC_ICON_H - 0.01:
					smalls += 1
			if seen_t >= 0.0 and float(t) / 60.0 > seen_t + 1.0:
				break
	var sq2: Dictionary = GameManager.squads.get(fsid, {})
	print("  натиск: ошеломлений после подъёма +%d, признак конницы %s" % [Unit.stand_stuns - stuns0, sq2.has("shock_cav_ms")])
	verdict("E3 после натиска конницы над отрядом-жертвой — белый «!» ошеломления", seen_t >= 0.0,
		"на %.1f с" % seen_t)
	verdict("E4 он крупный (%.2f м) и без мелкого дубля" % _SM.PANIC_ICON_H,
		absf(shock_h - _SM.PANIC_ICON_H) < 0.01 and smalls == 0 and max_dup <= 1,
		"высота %.2f м, белых «!» в пуле не больше %d, мелких замеров %d" % [shock_h, max_dup, smalls])
	verdict("E5 подпись — «Ошеломлены ударом конницы»", seen_t < 0.0 or sq2.has("shock_cav_ms") == (sm.tip_for(fsid) == _SM.TIP_SHOCK_CAV) or sm.kind_of(fsid) != _SM.KIND_SHOCK,
		"«%s»" % sm.tip_for(fsid))
	_free(foes)
	_free(cav)
	await pframes(5)

