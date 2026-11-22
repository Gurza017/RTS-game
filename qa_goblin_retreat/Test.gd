extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_goblin_retreat — РАЗБИТАЯ ОРДА ИДЁТ ЛЕЧИТЬСЯ (ТЗ 14.11.2026, п. 2,
## ручка perf_config.horde_mend, scripts/goblin/HordeMend.gd)
## ═══════════════════════════════════════════════════════════════════════════
## Песочница: 6 отрядов копейщиков игрока в «Защите», волна орды из двух
## отрядов копейщиков-гоблинов (штаб ArmyHQ), своя хижина в 80 м за ордой.
## Оба отряда выбиваются до 7 из 24 и срываются в панику.
##   R1 разбитые отряды вышли из волны (штаб их больше не ведёт);
##   R2 после конца паники в бой не возвращаются: бойцов орды с целью-игроком
##      (макс. за секунду) ≤ 2, центр отряда не ближе 25 м к фронту игрока;
##   R3 первый дошёл до хижины и лечится, второй стоит в очереди дальше от неё;
##   R4 оба вылечены (полный запас) и доукомплектованы до штата за еду;
##   R5 после лечения — на площадке сбора (вернувшийся, доступен волнам).
## Без ручки (A/B) — печать «вернулись в бой».
## Запуск: godot --headless --path . res://qa_goblin_retreat/Test.tscn [-- knob=horde_mend:0]

const _HutS := preload("res://scripts/goblin/GoblinHut.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _HM := preload("res://scripts/goblin/HordeMend.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _done := false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(500.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 500 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool) -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО"])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_goblin_retreat: прошло %d, провалов: %d ═════" % [_pass, _fail])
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

func _cent(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0, c.y) if c.x != INF else Vector3.INF

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	var sb = main.get("dev_sandbox")
	var gai = main.goblin_ai
	var c: Vector3 = sb.center if sb != null else Vector3.ZERO
	var on: bool = _Opt.horde_mend
	print("═════ ручка horde_mend = %s ═════" % str(on))
	var fwd := Vector3(0, 0, -1)     # орда идёт на -Z
	var side := Vector3(1, 0, 0)
	var foes: Array = []
	for i in range(6):
		foes.append(main._spawn_squad_block("spearman", P, c + Vector3(-35.0 + 14.0 * i, 0, -15.0), -fwd, side, 24, 8, 0.6))
	var mine: Array = []
	for i in range(2):
		mine.append(main._spawn_squad_block("goblin_spearman", G, c + Vector3(-8.0 + 16.0 * i, 0, 8.0), fwd, side, 24, 6, 0.8))
	var hut = _HutS.new()
	hut.faction = G
	main._world.add_child(hut)
	var hp := c + Vector3(0, 0, 80.0)
	hut.global_position = Vector3(hp.x, main.get_terrain_height(hp.x, hp.z), hp.z)
	await pframes(10)
	for s in foes:
		for m in GameManager.squads[s]["members"]:
			(m as Unit).stance = "defense"
	ResourceManager.set_amount(G, Constants.RESOURCE_FOOD, 5000.0)
	var w := {"id": 901, "tpl": "qa", "sids": mine.duplicate(), "name": "player_base",
		"pos": c + Vector3(0, 0, -15.0), "node": null, "tactic": "front", "stage": "march",
		"t0": gai.clock, "st_t": gai.clock, "men0": 0, "feint_done": false, "calm": 0.0,
		"pts": {}, "roles": {}, "dir": fwd, "track": {}}
	gai.waves.append(w)
	gai._deploy(w)
	# Бой 8 с, затем выбиваем до 7 и роняем в панику (детерминированно)
	for f in range(60 * 8):
		await get_tree().physics_frame
		gai._drain_orders()
		if f % 60 == 0:
			gai.clock += 1.0
			gai._waves_tick(1.0)
	for s in mine:
		var al: Array = _alive(int(s))
		for k in range(al.size() - 7):
			(al[k] as Unit).take_damage(1.0e6, null)
	await pframes(2)
	for s in mine:
		GameManager._start_panic(int(s))
	GameManager._drain_panic_queue(true)
	var front_c: Vector3 = Vector3.ZERO
	for s in foes:
		front_c += _cent(int(s))
	front_c /= float(foes.size())
	var out_of_wave := false
	var ret_max := 0
	var min_d := INF
	var panic_over_t := -1.0
	var st_seen: Dictionary = {}
	var q_ok := false
	var t := 0.0
	for f in range(60 * 200):
		await get_tree().physics_frame
		gai._drain_orders()
		if f % 60 != 0:
			continue
		t += 1.0
		gai.clock += 1.0
		gai._waves_tick(1.0)
		if on:
			_HM.tick(gai, 1.0)
		gai._guards_tick(1.0)
		if not out_of_wave:
			out_of_wave = not (w["sids"] as Array).has(mine[0]) and not (w["sids"] as Array).has(mine[1])
		var panicked := false
		for s in mine:
			if GameManager.squad_panicked(int(s)):
				panicked = true
		if panicked:
			continue
		if panic_over_t < 0.0:
			panic_over_t = t
		# Возврат в бой: бойцы с целью-игроком; центр отряда у фронта игрока
		var ret := 0
		for s in mine:
			for m in _alive(int(s)):
				var tg = (m as Unit).attack_target
				if tg != null and is_instance_valid(tg) and tg is Unit and (tg as Unit).faction == P:
					ret += 1
			var cc: Vector3 = _cent(int(s))
			if cc.x != INF and t - panic_over_t >= 3.0:
				min_d = minf(min_d, Vector2(cc.x - front_c.x, cc.z - front_c.z).length())
		if t - panic_over_t >= 3.0:
			ret_max = maxi(ret_max, ret)
		if on:
			var stt: Array = []
			for s in mine:
				var r: Variant = gai._mend.get(s)
				stt.append(String((r as Dictionary)["st"]) if r != null else "-")
			st_seen[str(stt)] = true
			# Один лечится, второй в очереди дальше от хижины
			if stt.has("mend") and stt.has("wait"):
				var dm := 0.0
				var dw := 0.0
				for i2 in range(2):
					var cc2: Vector3 = _cent(int(mine[i2]))
					var d2: float = Vector2(cc2.x - hp.x, cc2.z - hp.z).length()
					if stt[i2] == "mend": dm = d2
					else: dw = d2
				if dw > dm + 4.0:
					q_ok = true
			if gai._mend.is_empty() and t - panic_over_t > 10.0:
				break
		elif t - panic_over_t > 60.0:
			break
	print("  состояния лечения: %s" % str(st_seen.keys()))
	print("  с целью-игроком после паники (макс.): %d, ближе всего к фронту игрока: %.1f м" % [ret_max, min_d])
	if not on:
		print("  БЕЗ РУЧКИ: вернулись в бой — %s" % ("да" if ret_max > 2 or min_d < 25.0 else "нет"))
		_finish()
		return
	verdict("R1 разбитые отряды вышли из волны", out_of_wave)
	verdict("R2 в бой не возвращаются (с целью-игроком %d ≤ 2, до фронта ≥ 25 м: %.1f)" % [ret_max, min_d],
		ret_max <= 2 and min_d >= 25.0)
	verdict("R3 один лечится у хижины, второй ждёт в очереди дальше от неё", q_ok)
	var full_ok := true
	var hp_ok := true
	for s in mine:
		var al2: Array = _alive(int(s))
		if al2.size() < 24:
			full_ok = false
		for m in al2:
			if (m as Unit).current_health < (m as Unit).max_health - 0.5:
				hp_ok = false
		print("  отряд %d: живых %d" % [int(s), al2.size()])
	verdict("R4 оба вылечены (%s) и доукомплектованы до штата (%s), лечений %d, добрано %d" % [
		str(hp_ok), str(full_ok), gai.mend_done, gai.mend_refilled], hp_ok and full_ok and gai.mend_done == 2)
	verdict("R5 после лечения — на площадке сбора", gai._muster_slot.has(mine[0]) and gai._muster_slot.has(mine[1]))
	_finish()
