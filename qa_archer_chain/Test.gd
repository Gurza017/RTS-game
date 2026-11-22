extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ЦЕПОЧКА ЗАМКА У СТРЕЛКОВ (аудит .exe 16.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Партия 16.11: 97 из 110 сбросов приказа у лучников — «lock_lost_sight»
## пачкой у 5-15 отрядов в одну секунду. Группе дан ПКМ по одному отряду; тот
## выбит; переход замка на соседний отряд искал его в 16 м (рукопашная), а
## лучник стоит в 20+ м — соседа «нет», замок снят, группа встаёт.
##   A. Сосед дальше 16 м, но в дальности лука: замок ПЕРЕХОДИТ на него.
##   B. Та же сцена с ручкой lock_chain_ranged = false: замок снимается
##      (стенд видит дефект, а не зелёный при любом коде).
##   C. Сосед за дальностью лука + запас: замок снимается, приказ исчерпан.
##   D. Мечники: радиус цепочки прежний (сосед в 20 м — замок снимается).
## Числа — из свойств бойца (attack_range), не из конфига.
## Запуск: godot --headless --path . res://qa_archer_chain/Test.tscn
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _dbg := false

func _ready() -> void:
	get_tree().create_timer(240.0).timeout.connect(func():
		print("СТОРОЖ: стенд не завершился")
		print("провалов: %d" % (_fail + 1))
		get_tree().quit())
	call_deferred("_run")

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(title: String, ok: bool, detail: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [title, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + detail) if detail != "" else ""])

func _new(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit
	match kind:
		"archer":  u = Archer.new()
		"warrior": u = Warrior.new()
		_:         u = Spearman.new()
	u.faction = fac
	main.world_add(u)
	u.global_position = at
	return u

func _squad(kind: String, fac: int, center: Vector3, count: int) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(count):
		var p := center + Vector3(float(i % 5) * 0.6, 0.0, float(i / 5) * 0.6)
		var u := _new(kind, fac, p)
		u.post_pos = p
		u.set("_post_valid", true)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _sid_of(arr: Array) -> int:
	for u in arr:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			return (u as Unit).squad_id
	return 0

func _locked_on(men: Array, sid: int) -> int:
	var n := 0
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead() and bool((u as Unit).target_lock) \
				and int((u as Unit).get("_lock_squad")) == sid:
			n += 1
	return n

func _hp_sum(arr: Array) -> float:
	var h := 0.0
	for u in arr:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			h += float((u as Unit).current_health)
	return h

func _locked(men: Array) -> int:
	var n := 0
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead() and bool((u as Unit).target_lock):
			n += 1
	return n

func _cleanup(groups: Array) -> void:
	for g in groups:
		for u in g:
			if is_instance_valid(u):
				(u as Node).queue_free()
	await frames(5)

## Свои в нуле, цель A на оси Z в da, сосед B в db; цель выбивается, ждём.
## Чужие — копейщики в «Защите»: стоят и сами к стрелкам не идут
func _scene(kind: String, da: float, db: float) -> Array:
	var o := Vector3(0, 0, 0)
	var men: Array = _squad(kind, Constants.FACTION_PLAYER, o, 10)
	var a: Array = _squad("spearman", Constants.FACTION_ENEMY, o + Vector3(0, 0, da), 5)
	var b: Array = _squad("spearman", Constants.FACTION_ENEMY, o + Vector3(0, 0, db), 10)
	for u in a + b:
		(u as Unit).set_stance("defense")
		(u as Unit).sync_row()
	await frames(10)
	for u in men:
		(u as Unit).command_attack(a[0], true, false, true)
	await frames(30)
	var bsid: int = _sid_of(b)
	for u in a:
		if is_instance_valid(u):
			(u as Unit).take_damage(1e9, men[0])
	for k in range(8):
		await frames(30)
		if _dbg:
			var m: Unit = men[0]
			if k == 0:
				var be = GameManager.unit_grid.best_enemy(m, 19.0, 0.0)
				var be2 = GameManager.unit_grid.best_enemy(m, 40.0, 0.0)
				print("    best19=%s best40=%s ranged=%s rng=%.1f soa=%d bsoa=%d bdead=%s" % [str(be), str(be2), m._is_ranged(), m.attack_range, m._soa, (b[0] as Unit)._soa, (b[0] as Unit).is_dead()])
				if be2 is Unit:
					print("    be2 sid=%d pan=%s ghost=%s" % [(be2 as Unit).squad_id, (be2 as Unit)._panicked, (be2 as Unit)._ghost])
			print("    dbg +%d: lock=%s lsq=%d (сосед %d) state=%d chains=%d tgt=%s d=%.1f" % [(k + 1) * 30, m.target_lock,
				int(m.get("_lock_squad")), bsid, int(m.state), GameManager.lock_chains,
				str(m.attack_target != null and is_instance_valid(m.attack_target)),
				m.global_position.distance_to((b[0] as Unit).global_position)])
	return [men, a, b, bsid]

func _run() -> void:
	seed(4242)
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(5)
	for nm in ["enemy_ai", "goblin_ai"]:
		var ai = main.get(nm)
		if ai != null:
			ai.set_process(false)
			ai.set_physics_process(false)
	for n in get_tree().get_nodes_in_group("all_units"):
		(n as Node).queue_free()
	GameManager.world_bounds_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await frames(5)

	var probe: Unit = _new("archer", Constants.FACTION_PLAYER, Vector3(60, 0, 60))
	await frames(2)
	var rng: float = probe.attack_range
	probe.queue_free()
	var near: float = rng - 4.0                       # цель A: в дальности
	var mid: float = maxf(GameManager.LOCK_CHAIN_RANGE + 1.5, rng + 1.0)   # сосед: дальше 16 м, в луке + запас
	var far: float = rng + GameManager.LOCK_CHAIN_RANGED_PAD + 14.0
	print("дальность лука %.1f м; цель %.1f, сосед %.1f, дальний сосед %.1f" % [rng, near, mid, far])

	print("── A. сосед в дальности лука ──")
	var r: Array = await _scene("archer", near, mid)
	var men: Array = r[0]
	var on: int = _locked_on(men, int(r[3]))
	verdict("A1 замок перешёл на соседний отряд", on >= men.size() - 1, "под замком на соседе %d из %d" % [on, men.size()])
	# Замок без выстрела — тот же «встали»: стрелки обязаны выйти на дальность
	var hp0: float = _hp_sum(r[2])
	await frames(600)
	var aim: int = 0
	var dmin: float = INF
	for u in men:
		var t = (u as Unit).attack_target
		if t != null and is_instance_valid(t) and (t as Unit).squad_id == int(r[3]):
			aim += 1
		dmin = minf(dmin, (u as Unit).global_position.distance_to((r[2][0] as Unit).global_position))
	verdict("A2 по соседу идёт стрельба", _hp_sum(r[2]) < hp0 - 1.0,
		"целятся %d из %d, запас соседа %.0f → %.0f, ближний стрелок в %.1f м" % [aim, men.size(), hp0, _hp_sum(r[2]), dmin])
	await _cleanup([r[0], r[1], r[2]])

	print("── B. то же без правки (ручка lock_chain_ranged = false) ──")
	_Opt.lock_chain_ranged = false
	r = await _scene("archer", near, mid)
	men = r[0]
	on = _locked_on(men, int(r[3]))
	verdict("B1 без правки замок на соседа не переходит (стенд видит дефект)", on == 0, "под замком на соседе %d из %d" % [on, men.size()])
	_Opt.lock_chain_ranged = true
	await _cleanup([r[0], r[1], r[2]])

	print("── C. сосед за дальностью лука ──")
	r = await _scene("archer", near, far)
	men = r[0]
	var lk: int = _locked(men)
	verdict("C1 дальний сосед замок не берёт — приказ исчерпан", lk == 0, "под замком %d из %d" % [lk, men.size()])
	await _cleanup([r[0], r[1], r[2]])

	print("── D. рукопашная: радиус цепочки прежний ──")
	r = await _scene("warrior", 6.0, 6.0 + GameManager.LOCK_CHAIN_RANGE + 8.0)
	men = r[0]
	on = _locked_on(men, int(r[3]))
	verdict("D1 мечники на соседа дальше своего радиуса не переходят", on == 0, "под замком на соседе %d из %d" % [on, men.size()])
	await _cleanup([r[0], r[1], r[2]])

	print("")
	print("ИТОГ: прошло %d, провалов: %d" % [_pass, _fail])
	get_tree().quit()
