extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ВЫЛЕТ .EXE 13.11.2026 (дамп «Alfa 1.01 test.exe.45364.dmp»)
## ═══════════════════════════════════════════════════════════════════════════
## 0xc0000005 в Dictionary::getptr ← VariantKeyedSetGetDictionary::get ← VM:
## типизированный `sq["faction"]` у переменной Dictionary, в которой лежал Nil.
## Стек VM в дампе: _physics_process(delta) → такт морали (now, sid 750, sq,
## until = now − 134 мс) → _end_panic(750) → _enter_heal_queue(750) с sq = NIL.
## Цепочка: в "members" отряда остались только павшие (is_dead, ещё не
## вычищены), срок паники истёк → _end_panic → squad_members() РАСПУСКАЕТ
## отряд прямо в геттере → _enter_heal_queue читает squads[sid], которого уже
## нет. В отладке — SCRIPT ERROR (сводка шлюза её считает), в релизе проверка
## ключа и типа вырезана — вылет.
##   K1 отряд из одних павших: _end_panic доходит до конца, отряд распущен
##   K2 то же через такт морали (_morale_queue), как в партии
##   K3 живой отряд игрока после паники встаёт в очередь лечения (путь цел)
## Запуск: godot --headless --path . res://qa_crash1113/Test.tscn

const R := Constants.FACTION_ENEMY
const P := Constants.FACTION_PLAYER

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 240 с")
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
	print("\n═════ ИТОГ qa_crash1113: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, at: Vector3, fac: int) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	u.set_tick(false)
	return u

func _squad(kind: String, at: Vector3, n: int, fac: int) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for k in range(n):
		GameManager.add_to_squad(sid, _spawn(kind, at + Vector3(float(k) * 0.8, 0, 0), fac))
	return sid

## Павшие, ещё лежащие в "members": состояние DEAD без снятия из отряда —
## ровно то, что видел такт морали в партии
func _kill_in_place(sid: int) -> void:
	for m in (GameManager.squads[sid]["members"] as Array):
		(m as Unit).state = Unit.State.DEAD

func _panic_expired(sid: int) -> void:
	var sq: Dictionary = GameManager.squads[sid]
	sq["panic_until"] = Unit.game_ms() - 134
	sq["morale"] = 0.0

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander", "raid_manager", "boss_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	var at := Vector3(0.0, 0.0, 40.0)

	# K1 — прямой вызов, как в стеке дампа
	var s1: int = _squad("spearman", at, 5, R)
	_panic_expired(s1)
	_kill_in_place(s1)
	var reached := false
	GameManager._end_panic(s1)
	reached = true
	verdict("K1 _end_panic по отряду из павших доходит до конца, отряд распущен",
		reached and not GameManager.squads.has(s1),
		"отряд %d в реестре: %s" % [s1, str(GameManager.squads.has(s1))])

	# K2 — через такт морали (тот же путь, что в партии)
	var s2: int = _squad("spearman", at + Vector3(0, 0, 6), 5, R)
	_panic_expired(s2)
	_kill_in_place(s2)
	GameManager._morale_queue = [s2]
	GameManager._morale_timer = 999.0
	await pframes(3)
	verdict("K2 такт морали по отряду из павших с истёкшей паникой — без ошибки, отряд распущен",
		not GameManager.squads.has(s2), "отряд %d в реестре: %s" % [s2, str(GameManager.squads.has(s2))])

	# K3 — живой отряд игрока: конец паники ставит в очередь лечения
	var s3: int = _squad("spearman", at + Vector3(0, 0, 12), 5, P)
	_panic_expired(s3)
	GameManager._end_panic(s3)
	var hq: bool = GameManager.squads.has(s3) and bool((GameManager.squads[s3] as Dictionary).get("heal_queue", false))
	verdict("K3 живой отряд игрока после паники — в очереди лечения", hq,
		"heal_queue=%s" % str(hq))
	_finish()
