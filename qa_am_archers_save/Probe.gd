extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: ЛУЧНИКИ ПОД [A] НА СЕЙВЕ ВЛАДЕЛЬЦА (жалоба 20.11.2026, 02:10)
## ═══════════════════════════════════════════════════════════════════════════
## «В режиме [A] задние лучники упираются во впереди стоящий отряд, не могут
## подойти и не стреляют». Грузит файл сейва (не слот владельца — читает файл
## напрямую, ничего не пишет), печатает опись отрядов лучников игрока: состав,
## состояния, цель, стойка, [A], расстояние до ближайшего чужого и до своих
## дерущихся. Затем `am=`: всем отрядам лучников не дальше `near` м от чужих —
## [A] кликом (тот же путь, что у игрока):
##   am=self   — в точку у себя под ногами (центр группы);
##   am=front  — в центр ближайшего своего дерущегося рукопашного отряда;
##   am=behind — за врага (ближайший чужой + 15 м по ходу);
##   am=0      — приказа нет, смотрим как есть.
## Каждую секунду: у скольких враг в дальности, сколько стреляли за окно.
##   godot --headless --path . res://qa_am_archers_save/Probe.tscn --
##       [file=<.tts>] [am=self] [sec=40] [near=70] [knob=имя:значение]
##       [age=300 fight=150 speed=3] — состарить партию до боя у лучников
##       [setback=40] — перед [A] отвести лучников ходом на 40 м от ближайшего чужого

const _Diff := preload("res://scripts/game_difficulty_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _file := "E:/Games/_tts_saves_backup_1120/autosave.tts"
var _am := "self"
var _sec := 40.0
var _near := 70.0
var _age := 0.0
var _speed := 3.0
var _fight := 0          # ждать, пока рядом с лучниками не окажется столько чужих
var _setback := 0.0      # перед [A] отвести лучников ходом на столько метров от ближайшего чужого
var _verbose := 6

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("file="): _file = s.substr(5)
		elif s.begins_with("am="): _am = s.substr(3)
		elif s.begins_with("sec="): _sec = float(s.substr(4))
		elif s.begins_with("near="): _near = float(s.substr(5))
		elif s.begins_with("age="): _age = float(s.substr(4))
		elif s.begins_with("verbose="): _verbose = int(s.substr(8))
		elif s.begins_with("speed="): _speed = float(s.substr(6))
		elif s.begins_with("fight="): _fight = int(s.substr(6))
		elif s.begins_with("setback="): _setback = float(s.substr(8))
	var dog := Timer.new()
	dog.wait_time = 1500.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.timeout.connect(func(): print("СТОРОЖ: таймаут"); get_tree().quit(1))
	add_child(dog)
	dog.start()
	call_deferred("_run")

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d as Dictionary if typeof(d) == TYPE_DICTIONARY else {}

func _alive_of(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and (m as Unit).is_inside_tree():
			out.append(m)
	return out

func _foes() -> Array:
	var out: Array = []
	for u in GameManager._live_units:
		if not is_instance_valid(u):
			continue
		var uu := u as Unit
		if uu == null or uu.is_dead() or uu.faction == Constants.FACTION_PLAYER or uu.dormant:
			continue
		out.append(uu)
	return out

## Сетка 8 м по чужим — ближайший без квадрата
var _fg: Dictionary = {}
func _grid_build(foes: Array) -> void:
	_fg.clear()
	for f in foes:
		var p: Vector3 = (f as Unit).global_position
		var k := Vector2i(int(floor(p.x / 8.0)), int(floor(p.z / 8.0)))
		if not _fg.has(k):
			_fg[k] = []
		(_fg[k] as Array).append(f)

func _nearest_foe(p: Vector3, lim: float = 96.0) -> Unit:
	var c := Vector2i(int(floor(p.x / 8.0)), int(floor(p.z / 8.0)))
	var best: Unit = null
	var bd := INF
	var rings: int = int(ceil(lim / 8.0))
	for r in range(rings + 1):
		if best != null and float(r - 1) * 8.0 > bd:
			break
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var cell: Variant = _fg.get(c + Vector2i(dx, dz))
				if cell == null:
					continue
				for f in (cell as Array):
					if not is_instance_valid(f) or (f as Unit).is_dead():
						continue
					var fp: Vector3 = (f as Unit).global_position
					var d: float = Vector2(fp.x - p.x, fp.z - p.z).length()
					if d < bd:
						bd = d
						best = f
	return best

func _archer_squads() -> Array:
	var out: Array = []
	for k in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[k]
		if int(sq.get("faction", -1)) != Constants.FACTION_PLAYER:
			continue
		var al: Array = _alive_of(int(k))
		if al.is_empty() or (al[0] as Unit).stat_id != "archer":
			continue
		out.append(int(k))
	return out

func _shots(sids: Array) -> Dictionary:
	var out: Dictionary = {}
	for sid in sids:
		for a in _alive_of(sid):
			out[(a as Unit).get_instance_id()] = int((a as Unit).get("shots_fired"))
	return out

func _describe(sid: int, tag: String) -> void:
	var al: Array = _alive_of(sid)
	if al.is_empty():
		return
	var c2: Vector2 = GameManager.squad_centre_xz(sid)
	var mv := 0; var atk := 0; var idle := 0; var can := 0; var with_t := 0; var tgt_far := 0
	var dmin := INF; var dsum := 0.0
	var rng: float = (al[0] as Unit).attack_range
	for a in al:
		var u := a as Unit
		match int(u.state):
			Unit.State.MOVING: mv += 1
			Unit.State.ATTACKING: atk += 1
			_: idle += 1
		var nf: Unit = _nearest_foe(u.global_position)
		var d: float = INF if nf == null else Vector2(nf.global_position.x - u.global_position.x, nf.global_position.z - u.global_position.z).length()
		dmin = minf(dmin, d)
		dsum += minf(d, 200.0)
		if d <= u.attack_range:
			can += 1
		var t = u.attack_target
		if t != null and is_instance_valid(t):
			with_t += 1
			if u.global_position.distance_to((t as Node3D).global_position) > u.attack_range + 0.5:
				tgt_far += 1
	var cmd = main.selection_manager._squad_cmd()
	var dest: Vector3 = cmd.attack_move_dest(sid)
	var dd: float = -1.0 if dest == Vector3.INF else Vector2(dest.x - c2.x, dest.z - c2.y).length()
	print("  %s отр %4d: %2d чел, дальн %.1f | идут %2d бой %2d покой %2d | враг в дальности у %2d, с целью %2d (за дальностью %2d) | до врага мин %.1f сред %.1f | стойка %s | [A] %s (до точки %.1f, дерётся %s) | центр (%.0f, %.0f)" % [
		tag, sid, al.size(), rng, mv, atk, idle, can, with_t, tgt_far, dmin, dsum / float(al.size()),
		str(GameManager.squad_stance(sid)) if GameManager.has_method("squad_stance") else "?",
		str(cmd.is_attack_moving(sid)), dd, str(cmd.is_fighting(sid)), c2.x, c2.y])

func _run() -> void:
	await get_tree().process_frame
	var st: Dictionary = _read(_file)
	if st.is_empty():
		print("НЕ ПРОШЛО: файл не читается ", _file)
		get_tree().quit(1)
		return
	var meta: Dictionary = st.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	GameManager.pending_load = st
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(60)
	print("\n═════ сейв %s загружен: бойцов %d, отрядов %d, игровое время %.0f с ═════" % [
		_file.get_file(), GameManager._live_units.size(), GameManager.squads.size(), Unit.game_sec])
	if _age > 0.0:
		# Старение: до `age` секунд игры; с fight=N — до N чужих в 70 м от лучников
		var g0: float = Unit.game_sec
		var nxt: float = g0 + 5.0
		Engine.time_scale = _speed
		while Unit.game_sec - g0 < _age:
			await get_tree().physics_frame
			if Unit.game_sec < nxt:
				continue
			nxt += 5.0
			var ac := Vector3.ZERO
			var an := 0
			for sid0 in _archer_squads():
				var c0: Vector2 = GameManager.squad_centre_xz(sid0)
				if c0 != Vector2.INF:
					ac += Vector3(c0.x, 0.0, c0.y)
					an += 1
			if an == 0:
				break
			ac /= float(an)
			var close := 0
			var fl: Array = _foes()
			for f0 in fl:
				var fp0: Vector3 = (f0 as Unit).global_position
				if Vector2(fp0.x - ac.x, fp0.z - ac.z).length() <= 70.0:
					close += 1
			if int(Unit.game_sec - g0) % 30 < 5:
				print("  старение +%3.0f с: чужих не спит %d, в 70 м от лучников (%.0f, %.0f) — %d" % [Unit.game_sec - g0, fl.size(), ac.x, ac.z, close])
			if _fight > 0 and close >= _fight:
				print("  бой у лучников на +%.0f с: чужих рядом %d" % [Unit.game_sec - g0, close])
				break
		Engine.time_scale = 1.0
		await pframes(30)
	var sids: Array = _archer_squads()
	var all_f: Array = _foes()
	_grid_build(all_f)
	print("── отряды лучников игрока: %d; чужих бойцов на карте (не спят) %d ──" % [sids.size(), all_f.size()])
	var near_sids: Array = []
	for sid in sids:
		var c2: Vector2 = GameManager.squad_centre_xz(sid)
		if c2 == Vector2.INF:
			continue
		var nf: Unit = _nearest_foe(Vector3(c2.x, 0.0, c2.y), 200.0)
		var d: float = INF if nf == null else Vector2(nf.global_position.x - c2.x, nf.global_position.z - c2.y).length()
		if d <= _near:
			near_sids.append(sid)
		_describe(sid, "ДО  " if d <= _near else "дал.")
	if near_sids.is_empty():
		print("  рядом с врагом (%.0f м) отрядов лучников нет — берём все" % _near)
		near_sids = sids
	# ── приказ [A] ──────────────────────────────────────────────────────────
	var sm = main.selection_manager
	var men: Array = []
	var gc := Vector3.ZERO
	for sid in near_sids:
		for a in _alive_of(sid):
			men.append(a)
			gc += (a as Unit).global_position
	if men.is_empty():
		print("НЕ ПРОШЛО: лучников нет")
		get_tree().quit(1)
		return
	gc /= float(men.size())
	gc.y = 0.0
	var nfc: Unit = _nearest_foe(gc, 300.0)
	var dest: Vector3 = gc
	if nfc != null:
		var to: Vector3 = nfc.global_position - gc
		to.y = 0.0
		print("  центр группы лучников (%.0f, %.0f), ближайший чужой %s в %.1f м" % [gc.x, gc.z, nfc.stat_id, to.length()])
		if _am == "behind":
			dest = gc + to.normalized() * (to.length() + 15.0)
		elif _am == "front":
			dest = gc + to.normalized() * maxf(to.length() - 6.0, 0.0)
	if _setback > 0.0 and nfc != null:
		# Отвод ходом (ПКМ) на `setback` м от ближайшего чужого — как на скриншоте:
		# лучники стоят за своим фронтом дальше дальности лука
		var away: Vector3 = gc - nfc.global_position
		away.y = 0.0
		var back_pt: Vector3 = nfc.global_position + away.normalized() * _setback
		back_pt.y = 0.0
		sm.selected_units = men
		GameManager.on_selection_changed(sm.selected_units)
		await pframes(2)
		sm.order_at_world(back_pt, false)
		if sm.has_method("order_queue_flush"):
			sm.order_queue_flush()
		for _w in range(60 * 25):
			await get_tree().physics_frame
			if _w % 60 != 0:
				continue
			var mvn := 0
			for a in men:
				if is_instance_valid(a) and not (a as Unit).is_dead() and (a as Unit).state == Unit.State.MOVING:
					mvn += 1
			if mvn == 0:
				break
		men = []
		gc = Vector3.ZERO
		for sid in near_sids:
			for a in _alive_of(sid):
				men.append(a)
				gc += (a as Unit).global_position
		gc /= float(maxi(men.size(), 1))
		gc.y = 0.0
		_grid_build(_foes())
		nfc = _nearest_foe(gc, 300.0)
		dest = gc
		if nfc != null and _am != "self":
			var to2: Vector3 = nfc.global_position - gc
			to2.y = 0.0
			dest = gc + to2.normalized() * (to2.length() + 15.0 if _am == "behind" else maxf(to2.length() - 6.0, 0.0))
		print("  отвод ходом: центр группы (%.0f, %.0f), ближайший чужой в %.1f м" % [gc.x, gc.z,
			-1.0 if nfc == null else Vector2(nfc.global_position.x - gc.x, nfc.global_position.z - gc.z).length()])
		for sid in near_sids:
			_describe(sid, "ОТВ ")
	if _am != "0":
		sm.selected_units = men
		GameManager.on_selection_changed(sm.selected_units)
		await pframes(2)
		sm.order_at_world(dest, true)
		if sm.has_method("order_queue_flush"):
			sm.order_queue_flush()
		print("  [A] (%s) %d отрядам (%d чел.) в точку (%.0f, %.0f)" % [_am, near_sids.size(), men.size(), dest.x, dest.z])
	var s0: Dictionary = _shots(near_sids)
	var prev: Dictionary = s0
	var t0: float = Unit.game_sec
	var next: float = t0 + 1.0
	var can_sec := 0.0
	var fired_men: Dictionary = {}
	var idle_no_tgt_sec := 0.0
	var reach_sec := 0.0
	while Unit.game_sec - t0 < _sec:
		await get_tree().physics_frame
		if Unit.game_sec < next:
			continue
		next += 1.0
		_grid_build(_foes())
		var cur: Dictionary = _shots(near_sids)
		var n := 0; var mv := 0; var atk := 0; var idle := 0; var can := 0; var reach := 0; var shot := 0; var idle_bad := 0
		for sid in near_sids:
			for a in _alive_of(sid):
				var u := a as Unit
				n += 1
				match int(u.state):
					Unit.State.MOVING: mv += 1
					Unit.State.ATTACKING: atk += 1
					_: idle += 1
				var nf: Unit = _nearest_foe(u.global_position)
				var d: float = INF if nf == null else Vector2(nf.global_position.x - u.global_position.x, nf.global_position.z - u.global_position.z).length()
				if d <= u.attack_range:
					can += 1
				if d <= u.attack_range + 28.0:
					reach += 1
					if u.state != Unit.State.MOVING and d > u.attack_range \
							and (u.attack_target == null or not is_instance_valid(u.attack_target)):
						idle_bad += 1
				var iid: int = u.get_instance_id()
				if int(cur.get(iid, 0)) > int(prev.get(iid, 0)):
					shot += 1
				if int(cur.get(iid, 0)) > int(s0.get(iid, int(cur.get(iid, 0)))):
					fired_men[iid] = true
		prev = cur
		can_sec += float(can)
		reach_sec += float(reach)
		idle_no_tgt_sec += float(idle_bad)
		var t: float = Unit.game_sec - t0
		if int(t) % 2 == 0 or t < 4.0:
			print("  %4.0f с | лучн %3d: идут %3d бой %3d покой %3d | враг в дальности у %3d, в зоне подхода (+28 м) у %3d, из них стоят без цели за дальностью %3d | стреляли за 1 с %3d | стрелявших всего %3d" % [
				t, n, mv, atk, idle, can, reach, idle_bad, shot, fired_men.size()])
	print("\n── отряды после %.0f с ──" % _sec)
	var k := 0
	for sid in near_sids:
		_describe(sid, "ПОСЛЕ")
		k += 1
	var total := 0
	for sid in near_sids:
		total += _alive_of(sid).size()
	print("\n═════ ИТОГ (am=%s): лучников %d, стреляли хоть раз %d (%.0f %%); секунд-лучников «враг в зоне подхода» %.0f, из них «стоит без цели за дальностью» %.0f (%.0f %%); линий стрельбы %d, подходов %d ═════" % [
		_am, total, fired_men.size(), 100.0 * float(fired_men.size()) / maxf(float(total), 1.0),
		reach_sec, idle_no_tgt_sec, 100.0 * idle_no_tgt_sec / maxf(reach_sec, 1.0),
		int(main.selection_manager._squad_cmd().archer_lines), int(main.selection_manager._squad_cmd().archer_standoffs)])
	var cmd2 = main.selection_manager._squad_cmd()
	if "support_joins" in cmd2:
		print("   вступлений в поддержку %d, взводов из дозора %d" % [int(cmd2.support_joins), int(cmd2.watch_rearms)])
	get_tree().quit(0)
