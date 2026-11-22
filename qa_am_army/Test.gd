extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: АРМИЯ ×20 В [A] СКВОЗЬ ЗАСЛОН (ТЗ 04.11.2026, п. 1)
## ═══════════════════════════════════════════════════════════════════════════
## Песочница (sandbox_force): армия игрока пресетом «Армия ×20» — 10 отрядов
## копейщиков первой линией, мечники по флангам и в резерве, 7 отрядов
## лучников второй линией. На пути — заслон орды. Вся армия одним [A] в точку
## за заслоном (тот же командир, что у клавиши [A]).
##   A1 заслон выбит;
##   A2 ни один отряд не стоит «разорванным и замершим» дольше FROZEN_MAX_SEC:
##      кто-то рубится, а треть отряда стоит без цели дальше 6 м от своих
##      (жалоба: «пара человек дерётся, остальные стоят»);
##   A3 режим [A] снят со всех (дошли);
##   A4 каждый отряд у своей точки (не дальше ARRIVE_M);
##   A5 лучники не отстали: каждый отряд лучников у своей точки;
##   A6 боевой порядок цел: копья впереди луков по ходу марша.
## Ручка для A/B: `-- knob=squad_join_fight:0`.
## Запуск: godot --headless --path . res://qa_am_army/Test.tscn [-- foes=6]

const FROZEN_MAX_SEC := 6.0
const ARRIVE_M := 16.0
const FAR_IDLE_M := 6.0
const FROZEN_FRAC := 0.3

var main = null
var sb = null
var _pass := 0
var _fail := 0
var _log: Array = []
var FOES := 6
var LIMIT := 260.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("foes="):
			FOES = int(s.substr(5))
		elif s.begins_with("limit="):
			LIMIT = float(s.substr(6))
	call_deferred("_run")
	get_tree().create_timer(1200.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 1200 с")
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
	print("\n═════ ИТОГ qa_am_army: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	Engine.remove_meta("sandbox_force")
	get_tree().quit()

func _alive_of(fac: int) -> Array:
	var out: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			out.append(u)
	return out

func _sids_of(fac: int) -> Array:
	var out: Array = []
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq.get("faction", -1)) != fac:
			continue
		var live := 0
		for m in sq["members"]:
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
				live += 1
		if live > 0:
			out.append(int(sid))
	return out

func _kind(sid: int) -> String:
	return String((GameManager.squads[sid] as Dictionary).get("type", ""))

## Отряд «разорван и замер»: кто-то рубится, а доля стоящих без цели вдали
func _frozen(sid: int) -> bool:
	var sq: Dictionary = GameManager.squads[sid]
	var fighters: Array = []
	var idle: Array = []
	var n := 0
	for m in sq["members"]:
		if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
			continue
		n += 1
		var u := m as Unit
		var t = u.attack_target
		if u.state == Unit.State.ATTACKING and t != null and is_instance_valid(t) and not t.is_dead():
			fighters.append(u.global_position)
		elif u.state == Unit.State.IDLE and (t == null or not is_instance_valid(t)):
			idle.append(u.global_position)
	if fighters.is_empty() or n == 0:
		return false
	var far := 0
	for p in idle:
		var best := 1e9
		for f in fighters:
			best = minf(best, Vector2((f as Vector3).x - (p as Vector3).x, (f as Vector3).z - (p as Vector3).z).length())
		if best > FAR_IDLE_M:
			far += 1
	return float(far) >= float(n) * FROZEN_FRAC

## Разбор: состояния наших по родам, центр X наших и орды
func _diag() -> String:
	var st: Dictionary = {}
	var sx := 0.0
	var n := 0
	for u in _alive_of(Constants.FACTION_PLAYER):
		var k: String = "%s:%s" % [String((u as Unit).stat_id).substr(0, 4), Unit.State.keys()[(u as Unit).state]]
		st[k] = int(st.get(k, 0)) + 1
		sx += (u as Unit).global_position.x
		n += 1
	var gx := 0.0
	var gn := 0
	var gst: Dictionary = {}
	for u in _alive_of(Constants.FACTION_GOBLIN):
		gx += (u as Unit).global_position.x
		gn += 1
		var k2: String = Unit.State.keys()[(u as Unit).state]
		gst[k2] = int(gst.get(k2, 0)) + 1
	var refused := 0
	var cd_ready := 0
	var in_reach := 0
	for u in _alive_of(Constants.FACTION_PLAYER):
		if u is Archer:
			refused += int(u.get("shots_refused_range"))
		var tt = (u as Unit).attack_target
		if tt != null and is_instance_valid(tt) and (u as Unit).global_position.distance_to((tt as Node3D).global_position) <= (u as Unit).attack_range + 0.6:
			in_reach += 1
	var fired: int = int(GameManager.get("arrows_fired"))
	var df: int = fired - _last_fired
	_last_fired = fired
	return "наши x=%.0f %s | орда x=%.0f %s | стрел за 10 с %d, отказов дальности %d, цель на длине оружия %d" % [sx / maxf(n, 1), str(st), gx / maxf(gn, 1), str(gst), df, refused, in_reach]
var _last_fired := 0

func _dump_squads(sc, sids: Array) -> void:
	var am: Dictionary = sc.get("_am")
	for sid in sids:
		if not GameManager.squads.has(sid):
			continue
		var st: Dictionary = {}
		var n_id := 0
		var n_all := 0
		var near := 1e9
		for m in GameManager.squads[sid]["members"]:
			if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
				continue
			n_all += 1
			var u := m as Unit
			var k: String = Unit.State.keys()[u.state]
			st[k] = int(st.get(k, 0)) + 1
			var f = GameManager.army.nearest_of_side(u.global_position.x, u.global_position.z, Constants.FACTION_GOBLIN, 40.0)
			if f != null and is_instance_valid(f):
				near = minf(near, u.global_position.distance_to((f as Node3D).global_position))
		var e: Dictionary = am.get(sid, {})
		var cc: Vector2 = GameManager.squad_centre_xz(sid)
		if _kind(sid) == "archer":
			var tds: Array = []
			for m in GameManager.squads[sid]["members"]:
				if m != null and is_instance_valid(m) and (m as Unit).attack_target != null and is_instance_valid((m as Unit).attack_target):
					tds.append(snappedf((m as Unit).global_position.distance_to((m as Unit).attack_target.global_position), 0.1))
			tds.sort()
			print("      залп=%s до целей %s" % [str(GameManager.squad_volley_mode(sid)), str(tds)])
		print("    отряд %d %s центр (%.0f, %.0f) %s ближ. орда %.1f м | fighting=%s foe=%s hold=%s wait=%s clear=%s" % [
			sid, _kind(sid), cc.x, cc.y, str(st), near, str(e.get("fighting")), str(e.get("foe") != null),
			str(e.get("hold")), str(e.get("wait")), str(e.get("clear"))])

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	sb = main.get("dev_sandbox")
	if sb == null:
		verdict("A0 песочница поднялась", false)
		_finish()
		return
	var made: int = sb.spawn_army(0)
	verdict("A0 армия ×20 поставлена", made == 20, "отрядов %d" % made)
	var c: Vector3 = sb.center
	for i in range(FOES):
		var z: float = (float(i) - float(FOES - 1) * 0.5) * 10.0
		sb.spawn("goblin_spearman", 1, c + Vector3(8.0, 0.0, z), 0, Vector3(-1.0, 0.0, 0.0))
	await pframes(30)
	var sm = main.selection_manager
	var sc = sm.squad_commander()
	var men: Array = _alive_of(Constants.FACTION_PLAYER)
	sm.selected_units = men
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)
	var dest: Vector3 = c + Vector3(70.0, 0.0, 0.0)
	# Тем же путём, что клик игрока во взведённом [A]: звук, контур, мечи
	var fp = sm.get("_fp")
	var fl0: int = int(fp.get("am_flashes")) if fp != null else -1
	sm.order_at_world(dest, true)
	var n_am: int = int(sc.active_count)
	verdict("A7 клик [A] зажёг маркер (контур и мечи)", fp != null and int(fp.get("am_flashes")) == fl0 + 1,
		"вспышек %d → %d" % [fl0, int(fp.get("am_flashes")) if fp != null else -1])
	print("  [A] выдан: отрядов в режиме %d, бойцов игрока %d, орды %d" % [n_am, men.size(),
		_alive_of(Constants.FACTION_GOBLIN).size()])
	var sids: Array = _sids_of(Constants.FACTION_PLAYER)
	# Точки [A] читаются ПОСЛЕ раздачи очереди клика (order_batch): до неё у
	# отряда с отложенным маршем точка — сам клик (am_dest_after_queue)
	var q_wait := 0
	while not (sm.get("_order_q") as Array).is_empty() and q_wait < 600:
		await get_tree().process_frame
		q_wait += 1
	var dests: Dictionary = {}
	for sid in sids:
		dests[sid] = sc.attack_move_dest(sid)
	# ── Бой и марш ──────────────────────────────────────────────────────────
	var frozen_run: Dictionary = {}
	var frozen_max: float = 0.0
	var frozen_who: String = ""
	var t := 0.0
	var step := 30
	var limit := LIMIT
	while t < limit:
		await pframes(step)
		t += float(step) / 60.0
		for sid in sids:
			if not GameManager.squads.has(sid):
				continue
			if _frozen(sid):
				frozen_run[sid] = float(frozen_run.get(sid, 0.0)) + float(step) / 60.0
				if float(frozen_run[sid]) > frozen_max:
					frozen_max = float(frozen_run[sid])
					frozen_who = "отряд %d (%s)" % [sid, _kind(sid)]
			else:
				frozen_run[sid] = 0.0
		var foes: int = _alive_of(Constants.FACTION_GOBLIN).size()
		if int(t) % 10 == 0 and abs(t - round(t)) < 0.01:
			print("  t=%3.0f с: орды %d, в [A] %d, замер «замерших» макс %.1f с | %s" % [t, foes,
				int(sc.active_count), frozen_max, _diag()])
		if int(t) == 90 and abs(t - round(t)) < 0.01:
			_dump_squads(sc, sids)
		if foes == 0 and int(sc.active_count) == 0:
			break
	print("  конец на t=%.0f с" % t)
	verdict("A1 заслон выбит", _alive_of(Constants.FACTION_GOBLIN).is_empty(),
		"орды живых %d" % _alive_of(Constants.FACTION_GOBLIN).size())
	verdict("A2 нет «разорванного и замершего» дольше %.0f с" % FROZEN_MAX_SEC, frozen_max <= FROZEN_MAX_SEC,
		"дольше всех %.1f с — %s" % [frozen_max, frozen_who])
	verdict("A3 режим [A] снят со всех", int(sc.active_count) == 0, "в режиме %d" % int(sc.active_count))
	var worst := 0.0
	var worst_who := ""
	var worst_arch := 0.0
	var proj_sp: Array = []
	var proj_ar: Array = []
	for sid in sids:
		if not GameManager.squads.has(sid):
			continue
		var cc: Vector2 = GameManager.squad_centre_xz(sid)
		if cc == Vector2.INF:
			continue
		var d: Vector3 = dests[sid]
		var dd: float = Vector2(cc.x - d.x, cc.y - d.z).length()
		var k: String = _kind(sid)
		if dd > worst:
			worst = dd
			worst_who = "отряд %d (%s) в %.1f м" % [sid, k, dd]
		if k == "archer":
			worst_arch = maxf(worst_arch, dd)
			proj_ar.append(cc.x)
		elif k == "spearman":
			proj_sp.append(cc.x)
	verdict("A4 все у своих точек (≤ %.0f м)" % ARRIVE_M, worst <= ARRIVE_M, "дальше всех %s" % worst_who)
	verdict("A5 лучники не отстали (≤ %.0f м от точки)" % ARRIVE_M, worst_arch <= ARRIVE_M, "худший лучник %.1f м" % worst_arch)
	var msp := 0.0
	for x in proj_sp: msp += float(x)
	var mar := 0.0
	for x in proj_ar: mar += float(x)
	msp /= maxf(float(proj_sp.size()), 1.0)
	mar /= maxf(float(proj_ar.size()), 1.0)
	verdict("A6 копья впереди луков по ходу марша", msp > mar, "копья %.1f, луки %.1f (по оси марша)" % [msp, mar])
	print("  подтянуто к бою: отрядов-событий %d, бойцов %d" % [int(GameManager.get("join_pulls")), int(GameManager.get("join_men"))])
	_finish()
