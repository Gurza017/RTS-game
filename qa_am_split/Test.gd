extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_AM_SPLIT — [A]: голова отряда схватилась, хвост ушёл к точке (письмо
## 12.11.2026). Песочница (sandbox_force). Headless. Ручка am_squad_engage.
## ═══════════════════════════════════════════════════════════════════════════
## Отряд копейщиков игрока идёт [A] на MARCH_M по +X; сбоку от пути (LAT_M от
## оси) у головы стоит отряд красных. Скан командира идёт от медианы отряда на
## ~5 м — врага, сцепившегося с головой, он не видит.
## Серия: без ручки (контроль), с ручкой. Меряется:
##   ушедшие — живые бойцы ближе DEST_NEAR_M к точке [A], пока враг жив;
##   разброс — максимум по бою: дальний свой от центра врага.
##   B1 с ручкой к точке, пока враг жив, не ушёл никто (≤ 1);
##   B2 с ручкой разброс отряда в бою < SPREAD_MAX_M;
##   B3 с ручкой враг выбит;
##   B4 с ручкой после боя отряд дошёл до точки и режим [A] снят;
##   K  (контроль без ручки) — печать, вердикта нет: раскол может и не
##      воспроизвестись при данной раскладке.
## Запуск: godot --headless --path . res://qa_am_split/Test.tscn [-- lat=7 reds=16 kind=spearman]

const MARCH_M := 70.0
const DEST_NEAR_M := 15.0
const SPREAD_MAX_M := 30.0
const LIMIT_SEC := 90.0
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var sb = null
var _pass := 0
var _fail := 0
var _log: Array = []
var LAT := 4.0
var REDS := 16
var KIND := "spearman"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("lat="):
			LAT = float(s.substr(4))
		elif s.begins_with("reds="):
			REDS = int(s.substr(5))
		elif s.begins_with("kind="):
			KIND = s.substr(5)
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 600 с")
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
	_Opt.am_squad_engage = true
	print("\n═════ ИТОГ qa_am_split: прошло %d, провалов: %d ═════" % [_pass, _fail])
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
	for fac in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY]:
		for u in _alive_fac(fac):
			if (u as Unit).stat_id != &"worker":
				(u as Unit).take_damage(1e12)
	await pframes(30)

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
	var off: Dictionary = await _case(false)
	await _wipe()
	var on: Dictionary = await _case(true)
	print("\n  K без ручки: ушли к точке при живом враге %d, разброс %.1f м, присоединений %d, враг выбит %s" % [
		int(off["gone"]), float(off["spread"]), int(off["joins"]), str(off["won"])])
	print("  с ручкой:   ушли к точке при живом враге %d, разброс %.1f м, присоединений %d, враг выбит %s, дошли %s" % [
		int(on["gone"]), float(on["spread"]), int(on["joins"]), str(on["won"]), str(on["arrived"])])
	if not bool(on["met"]):
		# Враг в стороне от пути: столкновения не было — раскола нечего мерить
		print("  встречи не было (lat=%.1f): враг вне пути колонны, вердикты B не применимы" % LAT)
		verdict("B0 встреча на марше состоялась (раскладка стенда)", LAT >= 6.0)
		_finish()
		return
	verdict("B1 с ручкой к точке при живом враге не ушёл никто (≤ 1)", int(on["gone"]) <= 1, "ушли %d" % int(on["gone"]))
	verdict("B2 с ручкой отряд в бою не растянут (< %.0f м)" % SPREAD_MAX_M, float(on["spread"]) < SPREAD_MAX_M, "%.1f м" % float(on["spread"]))
	verdict("B3 с ручкой враг выбит", bool(on["won"]))
	verdict("B4 с ручкой после боя отряд у точки и [A] снят", bool(on["arrived"]), "до точки %.1f м" % float(on["dest_d"]))
	_finish()

func _case(knob: bool) -> Dictionary:
	_Opt.am_squad_engage = knob
	print("\n═════ %s РУЧКИ am_squad_engage ═════" % ("С" if knob else "БЕЗ"))
	var c: Vector3 = sb.center
	c.y = 0.0
	var fx := Vector3(1, 0, 0)
	var start: Vector3 = c + Vector3(-40, 0, 0)
	var mine: int = sb.spawn(KIND, 0, start, 0, fx)
	sb.set("_right_faction", Constants.FACTION_ENEMY)
	var red: int = sb.spawn("spearman", 1, c + Vector3(-12, 0, LAT + 3.0), REDS, -fx)
	await pframes(30)
	var sm = main.selection_manager
	var sc = sm.squad_commander()
	var j0: int = int(sc.engage_joins)
	sm.selected_units = _alive(mine)
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)
	var dest: Vector3 = start + Vector3(MARCH_M, 0, 0)
	sm.order_at_world(dest, true)
	var t := 0.0
	var gone_max := 0
	var spread := 0.0
	var won := false
	var met := false
	while t < LIMIT_SEC:
		await pframes(15)
		t += 0.25
		var foes: Array = _alive(red)
		if foes.is_empty():
			won = true
			if not sc.is_attack_moving(mine):
				break
			continue
		var fc := Vector3.ZERO
		for f in foes:
			fc += (f as Unit).global_position
		fc /= float(foes.size())
		var gone := 0
		for m in _alive(mine):
			var p: Vector3 = (m as Unit).global_position
			if Vector2(p.x - dest.x, p.z - dest.z).length() < DEST_NEAR_M:
				gone += 1
			# Разброс — только когда кто-то из наших уже в бою
			spread = maxf(spread, Vector2(p.x - fc.x, p.z - fc.z).length()) if _any_contact(mine) else spread
		gone_max = maxi(gone_max, gone)
		if not met and _any_contact(mine):
			met = true
	var cc: Vector2 = GameManager.squad_centre_xz(mine)
	var dd: float = Vector2(cc.x - dest.x, cc.y - dest.z).length() if cc != Vector2.INF else 999.0
	var arrived: bool = won and not sc.is_attack_moving(mine) and dd <= DEST_NEAR_M
	print("  t=%.1f с: ушли к точке (макс) %d, разброс %.1f м, враг выбит %s, до точки %.1f м, [A] %s" % [
		t, gone_max, spread, str(won), dd, str(sc.is_attack_moving(mine))])
	return {"gone": gone_max, "spread": spread, "won": won, "met": met, "arrived": arrived, "dest_d": dd,
		"joins": int(sc.engage_joins) - j0}

func _any_contact(sid: int) -> bool:
	for m in _alive(sid):
		var u := m as Unit
		var tt = u.attack_target
		if u.state == Unit.State.ATTACKING and tt != null and is_instance_valid(tt) and tt is Unit \
				and u.global_position.distance_to((tt as Unit).global_position) <= u.attack_range + 1.5:
			return true
	return false
