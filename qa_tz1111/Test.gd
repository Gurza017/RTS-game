extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ТЗ 11.11.2026, ФАЗА 3 — [A] АРМИЕЙ ПО ПЯТИ СЦЕНАРИЯМ, ЛЕС, ДИСТАНЦИИ
## ═══════════════════════════════════════════════════════════════════════════
##   Армия: 6 × копейщики, 2 × лучники, 2 × всадники, катапульты — песочница.
##   A. [A] на пустое место: все дошли, фронт широкий (не сжался в точку)
##   B. [A] на вражеский отряд: в контакте фронт широкий, лучники держат
##      дистанцию и стреляют, катапульты не лезут ближе min_range и стреляют;
##      после боя все доходят до своих точек широким строем
##   C. [A] в чёрную зону тумана: доходят, зона разведана
##   D. [A] через мини-карту в чёрную зону: приказ принят, доходят
##   E. [A] через мини-карту на разведанную территорию
##   F. Выход через лес: стена леса с проходом 14 м — все проходят, никто не
##      замирает дольше FROZEN_MAX_SEC
## Числа — из конфига (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_tz1111/Test.tscn

const _UStats := preload("res://scripts/unit_stats_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const ARRIVE_M := 16.0
const LIMIT_SEC := 150.0
const FROZEN_MAX_SEC := 8.0
const FAR_IDLE_M := 6.0
const FROZEN_FRAC := 0.3

var main = null
var sb = null
var sm = null
var sc = null
var mm = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _sids: Array = []
var _width0: float = 0.0

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(1500.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 1500 с")
		_finish())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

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
	Engine.time_scale = 1.0
	print("\n═════ ИТОГ qa_tz1111: прошло %d, провалов: %d ═════" % [_pass, _fail])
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

## Чужие обеих сторон (правая сторона песочницы — орда или красные)
func _foes() -> Array:
	var out: Array = _alive_of(G)
	out.append_array(_alive_of(Constants.FACTION_ENEMY))
	return out

func _alive_sids(sids: Array) -> Array:
	var out: Array = []
	for sid in sids:
		if GameManager.squads.has(sid) and _members(sid).size() > 0:
			out.append(sid)
	return out

func _members(sid: int) -> Array:
	var out: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return out
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _kind(sid: int) -> String:
	return String((GameManager.squads[sid] as Dictionary).get("type", ""))

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0.0, c.y) if c.x != INF else Vector3.INF

## Ширина фронта: размах центров отрядов поперёк оси марша (ось — X, поперёк — Z)
func _width(sids: Array, kinds: Array = []) -> float:
	var zmin := INF
	var zmax := -INF
	for sid in sids:
		if not kinds.is_empty() and not kinds.has(_kind(sid)):
			continue
		var c: Vector3 = _centre(sid)
		if c.x == INF:
			continue
		zmin = minf(zmin, c.z)
		zmax = maxf(zmax, c.z)
	return (zmax - zmin) if zmax > zmin else 0.0

## Отряд «разорван и замер»: кто-то рубится, а доля стоящих без цели вдали
func _frozen(sid: int) -> bool:
	var fighters: Array = []
	var idle: Array = []
	var n := 0
	for m in _members(sid):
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

func _select_army() -> void:
	var men: Array = []
	for sid in _alive_sids(_sids):
		men.append_array(_members(sid))
	sm.selected_units = men
	GameManager.on_selection_changed(sm.selected_units)

func _clear_foes() -> void:
	for u in _alive_of(G):
		(u as Unit).take_damage(1e12)
	for u in _alive_of(Constants.FACTION_ENEMY):
		(u as Unit).take_damage(1e12)

## Армия стенда у точки base фронтом к +X
func _spawn_army(base: Vector3) -> void:
	_sids.clear()
	var f := Vector3(1.0, 0.0, 0.0)
	for i in range(6):
		_sids.append(sb.spawn("spearman", 0, base + Vector3(0.0, 0.0, (float(i) - 2.5) * 14.0), 0, f, false))
	for i in range(2):
		_sids.append(sb.spawn("archer", 0, base + Vector3(-9.0, 0.0, (float(i) - 0.5) * 24.0), 0, f, false))
	for i in range(2):
		_sids.append(sb.spawn("horseman", 0, base + Vector3(-4.0, 0.0, (float(i) - 0.5) * 100.0), 0, f, false))
	_sids.append(sb.spawn("catapult", 0, base + Vector3(-18.0, 0.0, 0.0), 0, f, false))
	_sids = _sids.filter(func(s): return int(s) > 0)

func _kill_army() -> void:
	for sid in _sids:
		for m in _members(sid):
			(m as Unit).take_damage(1e12)
	_sids.clear()

## Ждать, пока все отряды дойдут до своих точек [A] (или истечёт срок).
## Возвращает {t, worst, worst_who, frozen_max, frozen_who, done}
func _wait_arrival(dests: Dictionary, limit: float, foes_too: bool = false) -> Dictionary:
	var t := 0.0
	var step := 30
	var frozen_run: Dictionary = {}
	var frozen_max := 0.0
	var frozen_who := ""
	while t < limit:
		await pframes(step)
		t += float(step) / 60.0
		var live: Array = _alive_sids(_sids)
		for sid in live:
			if _frozen(sid):
				frozen_run[sid] = float(frozen_run.get(sid, 0.0)) + float(step) / 60.0
				if float(frozen_run[sid]) > frozen_max:
					frozen_max = float(frozen_run[sid])
					frozen_who = "отряд %d (%s)" % [sid, _kind(sid)]
			else:
				frozen_run[sid] = 0.0
		var foes: int = _foes().size()
		if int(sc.active_count) == 0 and (not foes_too or foes == 0):
			break
	var worst := 0.0
	var worst_who := ""
	var per_kind: Dictionary = {}
	for sid in _alive_sids(_sids):
		var c: Vector3 = _centre(sid)
		var d: Variant = dests.get(sid)
		if c.x == INF or d == null:
			continue
		var dd: float = Vector2(c.x - (d as Vector3).x, c.z - (d as Vector3).z).length()
		per_kind[_kind(sid)] = maxf(float(per_kind.get(_kind(sid), 0.0)), dd)
		if dd > worst:
			worst = dd
			worst_who = "отряд %d (%s) в %.1f м" % [sid, _kind(sid), dd]
	return {"t": t, "worst": worst, "worst_who": worst_who, "frozen_max": frozen_max,
		"frozen_who": frozen_who, "per_kind": per_kind, "done": int(sc.active_count) == 0}

func _dests() -> Dictionary:
	# Очередь раздачи клика (order_batch) — до конца: точка [A] известна после неё
	sc.get_parent().call("order_queue_flush")
	var out: Dictionary = {}
	for sid in _alive_sids(_sids):
		out[sid] = sc.attack_move_dest(sid)
	return out

func _order_am(dest: Vector3) -> void:
	_select_army()
	await pframes(2)
	sm.order_at_world(dest, true)

func _click_minimap(world: Vector3, button: int) -> void:
	var r: Rect2 = mm.map_rect()
	var mp: Vector2 = mm.world_to_map(world)
	var sp: Vector2 = r.position + mp + Vector2(0.5, 0.5)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.position = sp
		e.global_position = sp
		e.button_mask = (MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT
			else MOUSE_BUTTON_MASK_RIGHT) if pressed else 0
		get_viewport().push_input(e, true)
		await frames(1)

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
	sm = main.selection_manager
	sc = sm.squad_commander()
	mm = main.get("minimap")
	main.set_process(false)
	# Панель песочницы накрывает верх мини-карты (стенд, не игра): прячем
	var sbui = sb.get_node_or_null("DevSandboxUI")
	if sbui != null:
		sbui.visible = false
	var c: Vector3 = sb.center
	print("  арена %s; ручки: am_archer_hold_fire=%s, forest_nav_solid=%s" % [str(c),
		str(_Opt.am_archer_hold_fire), str(_Opt.forest_nav_solid)])
	var base: Vector3 = c + Vector3(-40.0, 0.0, 0.0)
	_spawn_army(base)
	await pframes(30)
	_width0 = _width(_sids)
	var kinds: Dictionary = {}
	for sid in _sids:
		kinds[_kind(sid)] = int(kinds.get(_kind(sid), 0)) + 1
	print("  армия: %s, отрядов %d, ширина фронта %.0f м" % [str(kinds), _sids.size(), _width0])
	verdict("0 армия поставлена (копья, луки, всадники, катапульты)",
		int(kinds.get("spearman", 0)) == 6 and int(kinds.get("archer", 0)) == 2
			and int(kinds.get("horseman", 0)) == 2 and int(kinds.get("catapult", 0)) == 1)
	Engine.time_scale = 2.0
	await _block_a(c)
	await _block_b(c)
	await _block_c(c)
	await _block_d(c)
	await _block_e(c)
	await _block_f(c)
	_finish()

## ── A. [A] НА ПУСТОЕ МЕСТО ─────────────────────────────────────────────────
func _block_a(c: Vector3) -> void:
	print("\n── A. [A] на пустое место (70 м) ──")
	var dest: Vector3 = c + Vector3(30.0, 0.0, 0.0)
	await _order_am(dest)
	var n_am: int = int(sc.active_count)
	var dests: Dictionary = _dests()
	var r: Dictionary = await _wait_arrival(dests, LIMIT_SEC)
	var w: float = _width(_sids)
	print("  A разбор: в режиме %d, конец на %.0f с, дальше всех %s, ширина %.0f (была %.0f)" % [
		n_am, float(r["t"]), String(r["worst_who"]), w, _width0])
	verdict("A1 [A] принят всеми отрядами", n_am == _sids.size(), "%d из %d" % [n_am, _sids.size()])
	verdict("A2 все у своих точек (≤ %.0f м) и режим снят" % ARRIVE_M, float(r["worst"]) <= ARRIVE_M and bool(r["done"]),
		"дальше всех %s, режим снят=%s" % [String(r["worst_who"]), str(r["done"])])
	verdict("A3 фронт не сжался в точку (ширина ≥ 50 % исходной и ≥ 30 м)",
		w >= _width0 * 0.5 and w >= 30.0, "%.0f м" % w)

## ── B. [A] НА ВРАЖЕСКИЙ ОТРЯД ──────────────────────────────────────────────
func _block_b(c: Vector3) -> void:
	print("\n── B. [A] на вражеский отряд: фронт, лучники, катапульты ──")
	var foe_c: Vector3 = c + Vector3(75.0, 0.0, 0.0)
	var foes: Array = []
	for i in range(4):
		foes.append(sb.spawn("goblin_spearman", 1, foe_c + Vector3(0.0, 0.0, (float(i) - 1.5) * 9.0), 0,
			Vector3(-1.0, 0.0, 0.0), false))
	await pframes(10)
	var arrows0: int = int(GameManager.get("arrows_fired"))
	var w_start: float = _width(_sids, ["spearman"])
	await _order_am(foe_c)
	var dests: Dictionary = _dests()
	var cat_rng: float = _UStats.stat("catapult", "min_range", 6.0)
	var t := 0.0
	var step := 15
	var contact_t := -1.0
	var w_contact := 0.0
	var w_late := 0.0
	var arch_samples := 0
	var arch_near := 0       # лучник с целью ближе 0.5 дальности
	var arch_in_melee := 0   # лучник, стоящий вплотную к врагу (< 3 м)
	var cat_samples := 0
	var cat_too_close := 0
	var stones_max := 0
	var frozen_run: Dictionary = {}
	var frozen_max := 0.0
	var frozen_who := ""
	while t < LIMIT_SEC:
		await pframes(step)
		t += float(step) / 60.0
		var live: Array = _alive_sids(_sids)
		for sid in live:
			if _frozen(sid):
				frozen_run[sid] = float(frozen_run.get(sid, 0.0)) + float(step) / 60.0
				if float(frozen_run[sid]) > frozen_max:
					frozen_max = float(frozen_run[sid])
					frozen_who = "отряд %d (%s)" % [sid, _kind(sid)]
			else:
				frozen_run[sid] = 0.0
		var goblins: Array = _foes()
		var fighting := 0
		for u in _alive_of(P):
			if (u as Unit).state == Unit.State.ATTACKING:
				fighting += 1
		if contact_t < 0.0 and fighting >= 10:
			contact_t = t
			w_contact = _width(_sids, ["spearman"])
		if contact_t >= 0.0 and t - contact_t >= 12.0 and w_late == 0.0:
			w_late = _width(_sids, ["spearman"])
		if not goblins.is_empty():
			for u in _alive_of(P):
				var un := u as Unit
				var nearest := INF
				for g in goblins:
					nearest = minf(nearest, Vector2(un.global_position.x - (g as Unit).global_position.x,
						un.global_position.z - (g as Unit).global_position.z).length())
				if un.stat_id == "archer":
					arch_samples += 1
					if nearest < 3.0:
						arch_in_melee += 1
					if nearest < un.attack_range * 0.5:
						arch_near += 1
				elif un.stat_id == "catapult":
					cat_samples += 1
					if nearest < cat_rng:
						cat_too_close += 1
		stones_max = maxi(stones_max, get_tree().get_nodes_in_group("catapult_stones").size())
		if goblins.is_empty() and int(sc.active_count) == 0:
			break
	var arrows: int = int(GameManager.get("arrows_fired")) - arrows0
	var r: Dictionary = {"worst": 0.0, "worst_who": "", "per_kind": {}}
	var worst := 0.0
	var worst_who := ""
	var per_kind: Dictionary = {}
	for sid in _alive_sids(_sids):
		var cc: Vector3 = _centre(sid)
		var d: Variant = dests.get(sid)
		if cc.x == INF or d == null:
			continue
		var dd: float = Vector2(cc.x - (d as Vector3).x, cc.z - (d as Vector3).z).length()
		per_kind[_kind(sid)] = maxf(float(per_kind.get(_kind(sid), 0.0)), dd)
		if dd > worst:
			worst = dd
			worst_who = "отряд %d (%s) в %.1f м" % [sid, _kind(sid), dd]
	var w_end: float = _width(_sids, ["spearman"])
	print("  B разбор: контакт на %.0f с, конец на %.0f с; ширина копий: старт %.0f, контакт %.0f, +12 с %.0f, финал %.0f; стрел %d, лучник ближе ½ дальности %d/%d, вплотную %d; катапульта ближе %.0f м %d/%d, камней в полёте до %d; замерших макс %.1f с (%s); по родам %s" % [
		contact_t, t, w_start, w_contact, w_late, w_end, arrows, arch_near, arch_samples, arch_in_melee,
		cat_rng, cat_too_close, cat_samples, stones_max, frozen_max, frozen_who, str(per_kind)])
	# Разбор остатка чужих и всадников: где стоят, что делают
	var near_foes := 0
	var foe_st: Dictionary = {}
	var foe_far := 0.0
	for g in _foes():
		var gu := g as Unit
		var dd: float = Vector2(gu.global_position.x - foe_c.x, gu.global_position.z - foe_c.z).length()
		foe_far = maxf(foe_far, dd)
		if dd < 25.0:
			near_foes += 1
		var k: String = Unit.State.keys()[gu.state]
		foe_st[k] = int(foe_st.get(k, 0)) + 1
	print("  B остаток чужих: %d, у точки (< 25 м) %d, дальше всех %.0f м, состояния %s" % [_foes().size(), near_foes, foe_far, str(foe_st)])
	for sid in _alive_sids(_sids):
		if _kind(sid) != "horseman":
			continue
		var hst: Dictionary = {}
		var tgt := 0
		for m in _members(sid):
			var hu := m as Unit
			var k2: String = Unit.State.keys()[hu.state]
			hst[k2] = int(hst.get(k2, 0)) + 1
			if hu.attack_target != null and is_instance_valid(hu.attack_target):
				tgt += 1
		var hc: Vector3 = _centre(sid)
		print("  B всадники %d: центр %s, точка %s, состояния %s, с целью %d, [A]=%s" % [sid, str(hc), str(dests.get(sid)),
			str(hst), tgt, str(sc.is_attack_moving(sid))])
	verdict("B1 заслон у точки выбит и режим [A] снят", near_foes == 0 and int(sc.active_count) == 0,
		"чужих у точки %d (всего %d), в режиме %d" % [near_foes, _foes().size(), int(sc.active_count)])
	verdict("B2 в контакте фронт копий широкий (≥ 50 % стартового и ≥ 25 м)",
		contact_t >= 0.0 and w_contact >= w_start * 0.5 and w_contact >= 25.0,
		"контакт %.0f м, старт %.0f м" % [w_contact, w_start])
	verdict("B3 через 12 с боя фронт не схлопнулся (≥ 40 % стартового)", w_late >= w_start * 0.4,
		"%.0f м" % w_late)
	verdict("B4 лучники стреляли и держали дистанцию (вплотную ≤ 10 % замеров)",
		arrows > 0 and arch_samples > 0 and float(arch_in_melee) <= float(arch_samples) * 0.10,
		"стрел %d, вплотную %d из %d" % [arrows, arch_in_melee, arch_samples])
	verdict("B5 катапульты стреляли и не лезли ближе min_range (≤ 15 % замеров)",
		stones_max > 0 and cat_samples > 0 and float(cat_too_close) <= float(cat_samples) * 0.15,
		"камней до %d, ближе %d из %d" % [stones_max, cat_too_close, cat_samples])
	verdict("B6 после боя все у своих точек (≤ %.0f м)" % ARRIVE_M, worst <= ARRIVE_M, "дальше всех %s" % worst_who)
	verdict("B7 стрелки и катапульты дошли (≤ %.0f м)" % ARRIVE_M,
		float(per_kind.get("archer", 0.0)) <= ARRIVE_M and float(per_kind.get("catapult", 0.0)) <= ARRIVE_M,
		"луки %.1f, катапульты %.1f" % [float(per_kind.get("archer", 0.0)), float(per_kind.get("catapult", 0.0))])
	verdict("B8 после боя фронт широкий (≥ 50 % стартового)", w_end >= w_start * 0.5, "%.0f м" % w_end)
	verdict("B9 нет «разорванного и замершего» дольше %.0f с" % FROZEN_MAX_SEC, frozen_max <= FROZEN_MAX_SEC,
		"%.1f с %s" % [frozen_max, frozen_who])
	_clear_foes()
	await pframes(5)

## ── C. [A] В ЧЁРНУЮ ЗОНУ ТУМАНА ────────────────────────────────────────────
func _block_c(c: Vector3) -> void:
	print("\n── C. [A] в чёрную зону тумана ──")
	var fog = GameManager.fog
	if fog == null:
		verdict("C0 туман есть", false)
		return
	fog.enabled = true
	await pframes(30)
	var dest: Vector3 = c + Vector3(-60.0, 0.0, 60.0)
	# Ищем неразведанную точку на арене
	var tries := 0
	while fog.is_seen(dest.x, dest.z) and tries < 8:
		dest = c + Vector3(-60.0 + float(tries) * 12.0, 0.0, 70.0 - float(tries) * 4.0)
		tries += 1
	var black: bool = not fog.is_seen(dest.x, dest.z)
	verdict("C0 цель в чёрной зоне (не разведана)", black, "%s, seen=%s" % [str(dest), str(not black)])
	await _order_am(dest)
	var n_am: int = int(sc.active_count)
	var dests: Dictionary = _dests()
	var r: Dictionary = await _wait_arrival(dests, LIMIT_SEC)
	var w: float = _width(_sids)
	print("  C разбор: в режиме %d, конец на %.0f с, дальше всех %s, ширина %.0f" % [n_am, float(r["t"]),
		String(r["worst_who"]), w])
	verdict("C1 [A] в чёрную зону принят всеми", n_am == _alive_sids(_sids).size())
	verdict("C2 дошли (≤ %.0f м), режим снят" % ARRIVE_M, float(r["worst"]) <= ARRIVE_M and bool(r["done"]),
		"дальше всех %s" % String(r["worst_who"]))
	verdict("C3 цель разведана по приходу", fog.is_seen(dest.x, dest.z))
	verdict("C4 фронт широкий", w >= _width0 * 0.5 and w >= 30.0, "%.0f м" % w)

## ── D. [A] ЧЕРЕЗ МИНИ-КАРТУ В ЧЁРНУЮ ЗОНУ ──────────────────────────────────
func _block_d(c: Vector3) -> void:
	print("\n── D. [A] через мини-карту в чёрную зону ──")
	var fog = GameManager.fog
	if mm == null:
		verdict("D0 мини-карта есть", false)
		return
	# Восточнее и южнее всего, что разведано блоками B-C
	var dest: Vector3 = c + Vector3(80.0, 0.0, 85.0)
	var tries := 0
	while fog != null and fog.is_seen(dest.x, dest.z) and tries < 8:
		dest = c + Vector3(80.0 + float(tries) * 8.0, 0.0, 85.0 - float(tries) * 2.0)
		tries += 1
	verdict("D0 цель в чёрной зоне", fog != null and not fog.is_seen(dest.x, dest.z), str(dest))
	_select_army()
	await pframes(2)
	sm.set_attack_move_armed(true)
	var rr: Rect2 = mm.map_rect()
	var mp0: Vector2 = mm.world_to_map(dest)
	print("  D клик: карта %s, точка карты %s, экран %s" % [str(rr), str(mp0), str(rr.position + mp0)])
	await _click_minimap(dest, MOUSE_BUTTON_RIGHT)
	await pframes(2)
	if sm.attack_move_armed:
		# Клик не дошёл до мини-карты: кто перехватил точку?
		var hov = get_viewport().gui_get_hovered_control()
		print("  D клик НЕ ПРИНЯТ: взвод остался; под курсором %s" % (str(hov.get_path()) if hov != null else "ничего"))
	var n_am: int = int(sc.active_count)
	var dests: Dictionary = _dests()
	var near_ok := true
	for sid in dests:
		var d: Vector3 = dests[sid]
		# Сетка армии шириной ~100 м: фланговые точки в полусотне метров от клика
		if d == Vector3.INF or Vector2(d.x - dest.x, d.z - dest.z).length() > 70.0:
			near_ok = false
	verdict("D1 ПКМ по мини-карте при [A] — режим принят всеми, точки у клика", n_am == _alive_sids(_sids).size()
		and near_ok and not sm.attack_move_armed, "в режиме %d, взвод снят=%s" % [n_am, str(not sm.attack_move_armed)])
	var r: Dictionary = await _wait_arrival(dests, LIMIT_SEC)
	var w: float = _width(_sids)
	print("  D разбор: конец на %.0f с, дальше всех %s, ширина %.0f" % [float(r["t"]), String(r["worst_who"]), w])
	verdict("D2 дошли (≤ %.0f м), режим снят" % ARRIVE_M, float(r["worst"]) <= ARRIVE_M and bool(r["done"]),
		"дальше всех %s" % String(r["worst_who"]))
	verdict("D3 фронт широкий", w >= _width0 * 0.5 and w >= 30.0, "%.0f м" % w)
	# D4: верхняя кромка мини-карты (z у северного края) — приказ проходит?
	var top_dest: Vector3 = Vector3(c.x + 50.0, 0.0, -85.0)
	_select_army()
	await pframes(2)
	sm.set_attack_move_armed(true)
	await _click_minimap(top_dest, MOUSE_BUTTON_RIGHT)
	await pframes(2)
	var top_ok: bool = not sm.attack_move_armed and int(sc.active_count) > 0
	var hov2 = get_viewport().gui_get_hovered_control()
	verdict("D4 клик по верхней кромке мини-карты (z=-85) доходит до приказа", top_ok,
		"взвод снят=%s, в режиме %d, под курсором %s" % [str(not sm.attack_move_armed), int(sc.active_count),
			(str(hov2.get_path()) if hov2 != null else "ничего")])
	sm.set_attack_move_armed(false)
	for sid in _alive_sids(_sids):
		sc.cancel_squad(sid)
	await pframes(2)
	# Вернуть армию к центру (обычный марш), чтобы E считался от разведанной точки
	_select_army()
	await pframes(2)
	sm.order_at_world(c + Vector3(-20.0, 0.0, 0.0), false)
	var dmov: Dictionary = {}
	for sid in _alive_sids(_sids):
		dmov[sid] = c + Vector3(-20.0, 0.0, 0.0)
	await _wait_arrival(dmov, 80.0)

## ── E. [A] ЧЕРЕЗ МИНИ-КАРТУ НА РАЗВЕДАННОЕ ─────────────────────────────────
func _block_e(c: Vector3) -> void:
	print("\n── E. [A] через мини-карту на разведанную территорию ──")
	var fog = GameManager.fog
	var dest: Vector3 = c + Vector3(30.0, 0.0, 0.0)      # точка блока A — разведана
	verdict("E0 цель разведана", fog != null and fog.is_seen(dest.x, dest.z), str(dest))
	_select_army()
	await pframes(2)
	sm.set_attack_move_armed(true)
	await _click_minimap(dest, MOUSE_BUTTON_RIGHT)
	await pframes(2)
	var n_am: int = int(sc.active_count)
	var dests: Dictionary = _dests()
	var r: Dictionary = await _wait_arrival(dests, LIMIT_SEC)
	var w: float = _width(_sids)
	print("  E разбор: в режиме %d, конец на %.0f с, дальше всех %s, ширина %.0f" % [n_am, float(r["t"]),
		String(r["worst_who"]), w])
	verdict("E1 режим принят всеми", n_am == _alive_sids(_sids).size())
	verdict("E2 дошли (≤ %.0f м), режим снят" % ARRIVE_M, float(r["worst"]) <= ARRIVE_M and bool(r["done"]),
		"дальше всех %s" % String(r["worst_who"]))
	verdict("E3 фронт широкий", w >= _width0 * 0.5 and w >= 30.0, "%.0f м" % w)
	if fog != null:
		fog.enabled = false

## ── F. ВЫХОД ЧЕРЕЗ ЛЕС ─────────────────────────────────────────────────────
func _block_f(c: Vector3) -> void:
	print("\n── F. Выход армии через стену леса с проходом ──")
	# Армия заново у западного края арены; стена леса поперёк пути, проход 14 м
	_kill_army()
	await pframes(5)
	var base: Vector3 = c + Vector3(-55.0, 0.0, 0.0)
	_spawn_army(base)
	await pframes(20)
	var wall_x: float = c.x - 10.0
	var planted := 0
	var zz: float = -70.0
	while zz <= 70.0:
		if absf(zz) > 7.0:
			for dx in [-2.0, 0.0, 2.0]:
				main._plant_tree(Vector2(wall_x + dx, zz + (0.9 if dx == 0.0 else 0.0)), ResourceNode.FOREST_WALL, 1.0)
				planted += 1
		zz += 1.8
	await pframes(30)
	var dest: Vector3 = c + Vector3(50.0, 0.0, 0.0)
	var blocked: bool = GameManager.is_passable(wall_x, 30.0) == false
	print("  лес: деревьев %d по x=%.0f, проход |z| ≤ 7; клетка (x, 30) непроходима=%s" % [planted, wall_x, str(blocked)])
	verdict("F0 стена леса непроходима для навигации", blocked)
	await _order_am(dest)
	var dests: Dictionary = _dests()
	var r: Dictionary = await _wait_arrival(dests, LIMIT_SEC * 1.5)
	var passed := 0
	var total := 0
	for sid in _alive_sids(_sids):
		total += 1
		var cc: Vector3 = _centre(sid)
		if cc.x != INF and cc.x > wall_x + 8.0:
			passed += 1
	var w: float = _width(_sids)
	print("  F разбор: конец на %.0f с, прошли лес %d из %d, дальше всех %s, замерших макс %.1f с (%s), ширина %.0f, по родам %s" % [
		float(r["t"]), passed, total, String(r["worst_who"]), float(r["frozen_max"]), String(r["frozen_who"]), w, str(r["per_kind"])])
	verdict("F1 все отряды прошли сквозь проход в лесу", passed == total and total > 0, "%d из %d" % [passed, total])
	verdict("F2 все у своих точек (≤ %.0f м), режим снят" % ARRIVE_M, float(r["worst"]) <= ARRIVE_M and bool(r["done"]),
		"дальше всех %s" % String(r["worst_who"]))
	verdict("F3 никто не замер дольше %.0f с" % FROZEN_MAX_SEC, float(r["frozen_max"]) <= FROZEN_MAX_SEC,
		"%.1f с %s" % [float(r["frozen_max"]), String(r["frozen_who"])])
	verdict("F4 за лесом фронт снова широкий", w >= _width0 * 0.5 and w >= 30.0, "%.0f м" % w)
