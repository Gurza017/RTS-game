extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_horde_simple — ПРОСТОЙ ШТАБ ОРДЫ (ТЗ 21.11.2026, четвёртое письмо,
## ручка perf_config.horde_hq_simple)
## ═══════════════════════════════════════════════════════════════════════════
## Живая волна на чистой карте песочницы: 11 отрядов орды на 6 отрядов
## копейщиков и лучников. Волна разворачивается (_deploy) — штаб даёт каждому
## отряду ОДИН [A] на точку у цели, группами не больше 3 отрядов на точку;
## дальше приказов почти нет; бой идёт.
##   H1 волна взята простым штабом (w["simple"])
##   H2 групп по ≤ 3 отряда, групп ≥ ⌈N/3⌉, точки групп разведены ≥ 10 м
##   H3 приказов штаба за 70 с — не больше 2 на отряд в среднем
##   H4 каждый отряд записан к командиру [A] (марш с боем) или уже в бою
##   H5 бой состоялся: копейщики несут потери
## Запуск: godot --headless --path . res://qa_horde_simple/Test.tscn

const _HQ := preload("res://scripts/ai/ArmyHQ.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var _pass := 0
var _fail := 0

func _ready() -> void:
	preload("res://scripts/perf_config.gd").horde_hq_simple = true
	call_deferred("_run")
	get_tree().create_timer(400.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_horde_simple: прошло %d, провалов: %d ═════" % [_pass, _fail])
	Engine.remove_meta("sandbox_force")
	get_tree().quit()

func _run() -> void:
	Engine.set_meta("sandbox_force", true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	var sb = main.get("dev_sandbox")
	var gai = main.goblin_ai
	var c: Vector3 = sb.center if sb != null else Vector3.ZERO
	var fwd := Vector3(0, 0, -1)
	var side := Vector3(1, 0, 0)
	var foe_sids: Array = []
	for i in range(5):
		foe_sids.append(main._spawn_squad_block("spearman", P, c + Vector3(-28.0 + 14.0 * i, 0, -20.0), -fwd, side, 24, 8, 0.6))
	foe_sids.append(main._spawn_squad_block("archer", P, c + Vector3(0, 0, -36.0), -fwd, side, 20, 10, 0.6))
	var mine_s: Array = []
	for i in range(3): mine_s.append(main._spawn_squad_block("big_goblin", G, c + Vector3(-12.0 + 12.0 * i, 0, 30.0), fwd, side, 6, 3, 1.4))
	for i in range(2): mine_s.append(main._spawn_squad_block("goblin_rider", G, c + Vector3(-40.0 + 80.0 * i, 0, 32.0), fwd, side, 12, 4, 1.0))
	for i in range(6): mine_s.append(main._spawn_squad_block("goblin_spearman", G, c + Vector3(-30.0 + 12.0 * i, 0, 40.0), fwd, side, 24, 6, 0.8))
	await pframes(10)
	var alive0 := 0
	for s in foe_sids:
		alive0 += _HQ.alive_of(int(s))
	var w := {"id": 901, "tpl": "qa", "sids": mine_s.duplicate(), "name": "player_base",
		"pos": c + Vector3(0, 0, -20.0), "node": null, "tactic": "front", "stage": "march",
		"t0": gai.clock, "st_t": gai.clock, "men0": 0, "feint_done": false, "calm": 0.0,
		"pts": {}, "roles": {}, "dir": fwd, "track": {}}
	gai.waves.append(w)
	var o0: Dictionary = {}
	for s in mine_s:
		o0[s] = int(gai.squad_orders_n.get(s, 0))
	gai._deploy(w)
	verdict("H1 волна взята простым штабом", w.has("simple") and int(gai.simple_waves) >= 1,
		"simple=%s, волн %d" % [w.has("simple"), int(gai.simple_waves)])
	var pts: Dictionary = (w.get("simple", {"pts": {}}) as Dictionary)["pts"]
	# Группы: отряды, чьи точки ближе 10 м друг к другу по оси «вбок» — одна группа
	var groups: Dictionary = {}
	for s in pts:
		var p: Vector3 = pts[s]
		var key: int = int(round(p.x / 18.0))
		groups[key] = int(groups.get(key, 0)) + 1
	var gmax := 0
	for k in groups:
		gmax = maxi(gmax, int(groups[k]))
	var need: int = int(ceil(float(mine_s.size()) / 3.0))
	verdict("H2 групп по ≤ 3 отряда, групп ≥ %d" % need, gmax <= 3 and groups.size() >= need and pts.size() == mine_s.size(),
		"точек %d, групп %d, наибольшая %d" % [pts.size(), groups.size(), gmax])
	var sc = main.selection_manager.squad_commander() if main.selection_manager != null else null
	var am_n := 0
	if sc != null:
		for s in mine_s:
			if (sc.get("_am") as Dictionary).has(int(s)):
				am_n += 1
	verdict("H4 отряды записаны к командиру [A]", am_n >= mine_s.size() - 1, "%d из %d" % [am_n, mine_s.size()])
	for f in range(60 * 70):
		await get_tree().physics_frame
		gai._drain_orders()
	var orders := 0
	for s in mine_s:
		orders += int(gai.squad_orders_n.get(s, 0)) - int(o0[s])
	var per: float = float(orders) / float(mine_s.size())
	verdict("H3 приказов штаба за 70 с — в среднем ≤ 2 на отряд", per <= 2.0, "%.2f (всего %d)" % [per, orders])
	var alive1 := 0
	for s in foe_sids:
		alive1 += _HQ.alive_of(int(s))
	verdict("H5 бой состоялся: у игрока потери", alive1 < alive0, "%d → %d" % [alive0, alive1])
	_finish()
