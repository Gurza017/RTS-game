extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026 (второе письмо): кооп — орда сильнее и бьёт обе базы; без союза всё прежнее.
## A/B: knob=coop_horde:0
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m22_02_coop_horde"

const _Sp := preload("res://scripts/spawn_config.gd")
func _run() -> void:
	Engine.max_fps = 0
	GameManager.truce_override = 0
	_CMap.selected = _CMap.load_file("Main 4")
	keep_world = true
	var L = preload("res://scripts/lobby/LobbySetup.gd")
	L.reset_defaults()
	L.set_team(1, 1)
	await _boot()
	_quiet()
	await _cases()
	L.reset_defaults()
	_finish()

func _cases() -> void:
	var on: bool = _Opt.coop_horde
	var g = main.goblin_ai
	verdict("A1 карта без цитадели, в списке, кооп", _CMap.objects_of(_CMap.data, "citadel").is_empty() and _CMap.BUILTIN.has("Main 4") and _CMap.mode_of("Main 4") == "coop", "")
	verdict("A2 союз действует, усиление по ручке", Constants.allied(P, E) and _Sp.coop() == on, "")
	verdict("A3 рампа: объём растёт, пауза падает", (_Sp.coop_k(1000.0, 1) > 1.0 and _Sp.coop_k(3600.0, 1) > _Sp.coop_k(1000.0, 1) and _Sp.coop_k(3600.0, 2) < 0.6) == on, "")
	verdict("A4 потолки и копилка больше", (_Sp.field_cap(1000.0) > 900 and _Sp.horde_cap(1000.0) > 1800 and _Sp.food_bank_max() > 1600.0) == on, "")
	var chief: Building = g.chief
	verdict("A5 главная хата крепче", (chief.max_health >= 39000.0) == on, "%.0f" % chief.max_health)
	for f in [P, E]:
		_bld("res://scripts/Castle.gd", f, main.PLAYER_BASE_ANCHOR if f == P else main.ENEMY_BASE_ANCHOR)
	await frames(4)
	g.clock = 1200.0
	g._last_launch_clock = -1.0
	var sids: Array = []
	for k in range(6):
		sids.append(int(main.spawn_goblin_squad("goblin_spearman" if k % 3 else "goblin_rider", 10, g.village + Vector3(k * 6.0 - 15.0, 0, 26.0), false, 5000, false)))
	g.waves.clear()
	g._ready_q = [{"tpl": "big_a", "comp": [], "have": sids, "t0": 0.0}]
	g._plan = {}
	g._maybe_launch()
	var goals: Array = g.waves.map(func(w): return String(w["name"]))
	var each: Array = g.waves.map(func(w): return (w["sids"] as Array).size())
	verdict("B1 волна делится на обе базы", (g.waves.size() == 2 and goals.any(func(x): return x.begins_with("player_")) and goals.any(func(x): return x.begins_with("red_"))) == on, "%s %s" % [goals, each])
	var ev: bool = _Opt.coop_ally_even
	verdict("D1 союзник вровень: рабочих не больше 60", (main.enemy_ai.eco.worker_limit() == 60) == ev, "%d" % main.enemy_ai.eco.worker_limit())
	Constants.alliances_on = false
	verdict("D2 противник-красный — прежний потолок рабочих", main.enemy_ai.eco.worker_limit() == 100, "%d" % main.enemy_ai.eco.worker_limit())
	verdict("C1 без союза — прежние числа", _Sp.coop_k(3600.0, 1) == 1.0 and _Sp.field_cap(1000.0) == 900 and _Sp.horde_cap(1000.0) == 1800 and _Sp.waves_max() == 2, "")
	Constants.alliances_on = true
