extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ЛУЧНИКИ ПОД [A] ЗА СВОИМ ФРОНТОМ (жалоба 20.11.2026, скриншот 02:10)
## ═══════════════════════════════════════════════════════════════════════════
## «В режиме [A] задние лучники упираются во впереди стоящий отряд, не могут
## подойти и не стреляют». Сцена партии: свой фронт копейщиков (4 × 60) дерётся
## с толпой гоблинов (4 × 160), четыре отряда лучников стоят двумя линиями
## позади фронта, в `gap` м за дальностью лука. Игрок выделяет лучников и даёт
## [A] (тот же путь, что у клика) в точку:
##   A — у себя под ногами (приказ исчерпан сразу, бой — впереди);
##   B — в середину своего фронта;
##   C — за врага.
## Вердикты через 20 с: ≥ 80 % лучников выстрелили (или держат цель в
## дальности); никто не стоит 4 с подряд без цели при враге в зоне подхода
## (дальность + APPROACH м); в рукопашную лучники сами не вошли.
##   godot --headless --path . res://qa_am_archers_save/Test.tscn -- [only=a|b|c]
##       [gap=10] [range=25] [squads=4] [forge=archer_1a,...] [knob=имя:значение]
## gap — на сколько метров ближайший чужой дальше дальности лука на старте

const _Opt := preload("res://scripts/perf_config.gd")
const APPROACH := 28.0

var main = null
var sb = null
var _only := ""
var _gap := 10.0
var _range := 0.0
var _squads := 4
var _forge: Array = []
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
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("only="): _only = s.substr(5)
		elif s.begins_with("gap="): _gap = float(s.substr(4))
		elif s.begins_with("range="): _range = float(s.substr(6))
		elif s.begins_with("squads="): _squads = int(s.substr(7))
		elif s.begins_with("forge="): _forge = Array(s.substr(6).split(","))
	var dog := Timer.new()
	dog.wait_time = 900.0
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился — НЕ ПРОШЛО")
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

func _near_d(p: Vector3, foes: Array) -> float:
	var best := INF
	for e in foes:
		var ep: Vector3 = (e as Unit).global_position
		best = minf(best, Vector2(ep.x - p.x, ep.z - p.z).length())
	return best

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	sb = main.get("dev_sandbox")
	if sb == null:
		print("НЕ ПРОШЛО: песочница не поднялась")
		get_tree().quit(1)
		return
	for nid in _forge:
		GameManager.finish_research(Constants.FACTION_PLAYER, String(nid))
	for sc in ["a", "b", "c"]:
		if _only != "" and _only != sc:
			continue
		await _scene(sc)
		sb.clear_all()
		await pframes(30)
	print("═════ ИТОГ qa_am_archers_save: прошло %d, провалов: %d ═════" % [_pass, _fail])
	Engine.remove_meta("sandbox_force")
	get_tree().quit(0)

func _scene(sc: String) -> void:
	var c: Vector3 = sb.center
	var X := Vector3(1.0, 0.0, 0.0)
	var Z := Vector3(0.0, 0.0, 1.0)
	var melee: Array = []
	var foes: Array = []
	var arch: Array = []
	# Орда — третья сторона (у красных свой поводок погони, до фронта не дойдут)
	sb.set("_right_faction", Constants.FACTION_GOBLIN)
	for i in range(4):
		var z: float = (float(i) - 1.5) * 13.0
		melee.append(sb.spawn("spearman", 0, c - X * 5.0 + Z * z, 0, X))
		foes.append(sb.spawn("goblin_spearman", 1, c + X * 12.0 + Z * z, 160, -X))
	# Лучники: две линии по два отряда — задние стоят ЗА передними
	# Передняя шеренга лучников — в (дальность + gap) м от линии контакта (x ≈ −2)
	var rng0: float = _range if _range > 0.0 else 15.0
	var ax: float = -2.0 - rng0 - _gap
	for i in range(_squads):
		var z2: float = (float(i % 2) - 0.5) * 12.0 + float((i / 4) % 2) * 5.0
		var x2: float = ax - float(i / 2) * 7.0
		arch.append(sb.spawn("archer", 0, c + X * x2 + Z * z2, 0, X))
	if _range > 0.0:
		for a0 in _alive(arch):
			(a0 as Unit).attack_range = _range
			(a0 as Unit)._soa_push_stats()
	for sid in melee:
		GameManager.on_squad_stance(sid, "defense")
	await pframes(20)
	# Орда идёт на фронт (как волна): каждому — ближайший копейщик, без замка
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
	# Ждём контакта: кто-то из копейщиков бьётся
	var hit := 0
	for _k in range(1200):
		await get_tree().physics_frame
		hit = 0
		for m in _alive(melee):
			var mu := m as Unit
			if mu.state == Unit.State.ATTACKING and mu.attack_target != null and is_instance_valid(mu.attack_target) \
					and mu.global_position.distance_to((mu.attack_target as Node3D).global_position) <= mu.attack_range + 1.5:
				hit += 1
		if hit >= 20:
			break
	if hit < 20:
		print("  ВНИМАНИЕ: фронт не вступил в бой (бьются %d) — сцена не та" % hit)
		_fail += 1
	await pframes(60)
	var ar0: Array = _alive(arch)
	var rng: float = (ar0[0] as Unit).attack_range
	var gc := Vector3.ZERO
	for a in ar0:
		gc += (a as Unit).global_position
	gc /= float(ar0.size())
	gc.y = 0.0
	var dest: Vector3 = gc
	var title := "A: [A] в точку под ногами"
	if sc == "b":
		dest = c - X * 5.0
		title = "B: [A] в середину своего фронта"
	elif sc == "c":
		dest = c + X * 30.0
		title = "C: [A] за врага"
	var fa0: Array = _alive(foes)
	var d0 := INF
	for a in ar0:
		d0 = minf(d0, _near_d((a as Unit).global_position, fa0))
	var sm = main.selection_manager
	sm.selected_units = ar0
	GameManager.on_selection_changed(sm.selected_units)
	await pframes(2)
	sm.order_at_world(dest, true)
	if sm.has_method("order_queue_flush"):
		sm.order_queue_flush()
	print("\n═════ %s: лучников %d (%d отр.), дальность %.1f м, до ближайшего чужого %.1f м; копейщиков %d, гоблинов %d ═════" % [
		title, ar0.size(), _squads, rng, d0, _alive(melee).size(), fa0.size()])
	var shots0: Dictionary = {}
	for a in ar0:
		shots0[(a as Unit).get_instance_id()] = int((a as Unit).get("shots_fired"))
	var fired: Dictionary = {}
	var closest := INF
	var good := 0
	var bad := 0
	var n_end := 0
	var bad_log: Array = []
	var streak: Dictionary = {}     # iid -> секунд подряд «стоит без цели»
	var in_rng: Dictionary = {}     # iid -> хоть раз видел врага в дальности
	var gc_arr := Vector3.INF        # центр лучников в миг, когда все встали
	for f in range(20 * 60 + 1):
		await get_tree().physics_frame
		if f % 60 != 0:
			continue
		var aa: Array = _alive(arch)
		var fa: Array = _alive(foes)
		if aa.is_empty() or fa.is_empty():
			break
		var fa_calm: Array = []
		for fo in fa:
			var fu := fo as Unit
			if not (fu.is_panicked() or GameManager.squad_panicked(fu.squad_id)):
				fa_calm.append(fo)
		var mv := 0; var atk := 0; var idle := 0; var can := 0
		good = 0
		bad = 0
		bad_log.clear()
		for a in aa:
			var u := a as Unit
			var iid: int = u.get_instance_id()
			if int(u.get("shots_fired")) > int(shots0.get(iid, 0)):
				fired[iid] = true
			match int(u.state):
				Unit.State.MOVING: mv += 1
				Unit.State.ATTACKING: atk += 1
				_: idle += 1
			closest = minf(closest, _near_d(u.global_position, fa))
			# Бегущий в панике — не «враг в зоне»: стрелки под [A] его не
			# догоняют (ТЗ 20.11.2026, четвёртое письмо, п. 5, am_no_panic_chase)
			var d: float = _near_d(u.global_position, fa_calm)
			var t = u.attack_target
			var has_t: bool = t != null and is_instance_valid(t)
			var t_in: bool = has_t and u.global_position.distance_to((t as Node3D).global_position) <= u.attack_range + 0.5
			if d <= rng:
				can += 1
				in_rng[iid] = true
			if fired.has(iid) or t_in:
				good += 1
			# «Стоит» — не идёт и цели в дальности нет 4 с подряд (кромка дальности
			# у отступающего фронта мигает секунду-другую — это не простой)
			if u.state != Unit.State.MOVING and not t_in and d > rng and d <= rng + APPROACH:
				streak[iid] = int(streak.get(iid, 0)) + 1
			else:
				streak.erase(iid)
			if int(streak.get(iid, 0)) >= 4:
				bad += 1
				if bad_log.size() < 4:
					bad_log.append("отр %d %s до врага %.1f м цель %s" % [u.squad_id, Unit.State.keys()[u.state], d, "есть" if has_t else "нет"])
		n_end = aa.size()
		if mv == 0 and not gc_arr.is_finite():
			gc_arr = Vector3.ZERO
			for a3 in aa:
				gc_arr += (a3 as Unit).global_position
			gc_arr /= float(aa.size())
			gc_arr.y = 0.0
		if f % 240 == 0:
			print("  %4.0f с | лучн %3d: идут %3d бой %3d покой %3d | враг в дальности у %3d | стреляли %3d | стоят без цели в зоне подхода %3d | копейщиков %3d гоблинов %3d" % [
				float(f) / 60.0, aa.size(), mv, atk, idle, can, fired.size(), bad, _alive(melee).size(), fa.size()])
	for s in bad_log:
		print("      стоит: %s" % s)
	var cmd = sm._squad_cmd()
	var in_c := 0
	for ms in melee:
		if GameManager.squad_in_combat(ms):
			in_c += 1
	print("   линий стрельбы %d, поштучных подходов %d, отказов сектора %d, вступлений в поддержку %d; своих отрядов фронта «в бою» %d из %d; ближе всего к врагу %.1f м" % [
		int(cmd.archer_lines), int(cmd.archer_standoffs), int(cmd.cone_skips), int(cmd.get("support_joins")) if "support_joins" in cmd else -1,
		in_c, melee.size(), closest])
	var tag: String = sc.to_upper()
	# РАЗВОРОТ 21.11.2026 (решение владельца, am_archer_hold_at_dest): дошедшие
	# лучники стоят и бьют тех, кто в радиусе, никуда не ходят. Приказ «под
	# ноги» исчерпан сразу — отряд обязан остаться на месте
	if sc == "a" and _Opt.am_archer_hold_at_dest:
		var gc2 := Vector3.ZERO
		var aa2: Array = _alive(arch)
		for a in aa2:
			gc2 += (a as Unit).global_position
		gc2 /= maxf(1.0, float(aa2.size()))
		gc2.y = 0.0
		var g0: Vector3 = gc_arr if gc_arr.is_finite() else gc
		var moved: float = Vector2(gc2.x - g0.x, gc2.z - g0.z).length()
		var elig := 0
		var shot := 0
		for iid in in_rng:
			elig += 1
			if fired.has(iid):
				shot += 1
		verdict("A1 дошедшие лучники стоят на месте (центр после того, как встали, сдвинулся ≤ 3 м)", moved <= 3.0, "%.1f м" % moved)
		verdict("A2 у кого враг в дальности — стреляли ≥ 80 %", elig == 0 or float(shot) >= float(elig) * 0.8,
			"%d из %d" % [shot, elig])
		verdict("A3 лучники в рукопашную не вошли сами (до врага ≥ 4 м, пока фронт стоит)",
			closest >= 4.0 or _alive(melee).size() < 60, "минимум %.1f м, копейщиков %d" % [closest, _alive(melee).size()])
		return
	verdict("%s1 через 20 с выстрелили или держат цель в дальности ≥ 80 %% лучников" % tag,
		float(good) >= float(n_end) * 0.8, "%d из %d" % [good, n_end])
	verdict("%s2 никто не стоит 4 с без цели при враге в зоне подхода (дальность + %.0f м), ≤ 5 %%" % [tag, APPROACH],
		float(bad) <= float(n_end) * 0.05, "%d из %d" % [bad, n_end])
	verdict("%s3 лучники в рукопашную не вошли сами (до врага ≥ 4 м, пока фронт стоит)" % tag,
		closest >= 4.0 or _alive(melee).size() < 60, "минимум %.1f м, копейщиков %d" % [closest, _alive(melee).size()])
