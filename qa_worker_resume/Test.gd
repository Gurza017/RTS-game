extends Node
## СТЕНД ТЗ 24.11.2026, п. 3: рабочий, отбивавший атаку, после боя
## возвращается к своей работе (ручка worker_resume_after_fight)
##   A  самооборона (не приказ игрока): враг убит — рабочий снова у дерева
##   B  приказ игрока (замок цели): после боя к дереву НЕ возвращается
##   C  ручка выключена — стоит без дела (как было)
const _Opt := preload("res://scripts/perf_config.gd")
var main = null
var verdicts: Array = []

func _ready() -> void:
	call_deferred("_run")

func pf(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	verdicts.append(ok)
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _run() -> void:
	get_tree().create_timer(300.0).timeout.connect(func():
		print("  СТОРОЖ: стенд завис"); get_tree().quit(2))
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	GameManager.world_bounds_enabled = false
	_Opt.sprite_lod = false
	await pf(10)
	await _case("A", Vector3(400, 0, 400), false, true, true)
	await _case("B", Vector3(440, 0, 400), true, true, false)
	await _case("C", Vector3(480, 0, 400), false, false, false)
	var bad := 0
	for v in verdicts:
		if not v: bad += 1
	print("═════ ИТОГ qa_worker_resume: прошло %d, провалов: %d ═════" % [verdicts.size() - bad, bad])
	get_tree().quit()

func _case(tag: String, at: Vector3, lock: bool, knob: bool, want_back: bool) -> void:
	_Opt.worker_resume_after_fight = knob
	var tree := ResourceNode.new()
	tree.resource_type = Constants.RESOURCE_WOOD
	main.world_add(tree)
	tree.global_position = at
	var w := Worker.new()
	w.faction = Constants.FACTION_PLAYER
	main.world_add(w)
	w.global_position = at + Vector3(-2.0, 0, 0)
	await pf(5)
	w.command_gather(tree)
	await pf(120)
	var gath0: bool = w.gather_target == tree
	var foe := Spearman.new()
	foe.faction = Constants.FACTION_ENEMY
	main.world_add(foe)
	foe.global_position = w.global_position + Vector3(1.2, 0, 0)
	await pf(3)
	foe.set_tick(false)
	w.command_attack(foe, true, false, lock)
	await pf(30)
	var fought: bool = w.attack_target == foe and w.gather_target == null
	foe.take_damage(99999.0, null)
	await pf(240)
	var back: bool = w.gather_target == tree
	verdict("%s1 рабочий рубил, затем бросил работу ради боя" % tag, gath0 and fought, "рубил=%s дрался=%s" % [gath0, fought])
	verdict("%s2 после боя %s" % [tag, "вернулся к дереву" if want_back else "к дереву НЕ вернулся"], back == want_back,
		"у дерева=%s состояние %s (lock=%s ручка=%s)" % [back, Unit.State.keys()[w.state], lock, knob])
	_Opt.worker_resume_after_fight = true
