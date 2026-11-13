extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ФАЗЫ ПАРТИИ ПЕРЕЖИВАЮТ ЗАГРУЗКУ (ТЗ 03.11.2026, баг сохранения)
## ═══════════════════════════════════════════════════════════════════════════
## «Загруженная поздняя партия снова в мире»: видимые часы, мир красного ИИ и
## часы/фаза орды стартовали с нуля. Слепок 40-й минуты → новая сцена Main:
##   A1 часы партии, A2 видимые часы, B1-B2 мир красного окончен и таймер тот
##   же, C1-C3 часы орды, фаза «война», номер волны; D1 старый слепок без
##   ключей «phases» выводит фазы из часов партии.
## Запуск: godot --headless --path . res://qa_save_phases/Test.tscn

const _Save := preload("res://scripts/SaveLoadManager.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _done: bool = false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 240 с")
			_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_save_phases: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)

func _quiet() -> void:
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "cav_commander", "lair_director",
			"pig_boss_cmd", "assault_event", "autosave"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)

func _boot() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(14)
	_quiet()
	await pframes(4)

func _reboot(state: Dictionary) -> void:
	var old = main
	main = null
	get_tree().root.remove_child(old)
	old.queue_free()
	await pframes(3)
	GameManager.pending_load = state
	await _boot()
	await pframes(6)

func _run() -> void:
	await _boot()
	var T := 2400.0
	main.set_game_clock(T)
	main.set("_match_clock", T)
	var ai = main.enemy_ai
	var gai = main.goblin_ai
	ai.set("_peace_timer", T)
	ai.set("_peace_over", true)
	gai.set("clock", T)
	gai.set("phase", "war")
	gai.set("_last_launch_clock", T - 120.0)
	gai.set("_wave_seq", 4)
	var state: Dictionary = _Save.capture(main)
	await _reboot(state)
	ai = main.enemy_ai
	gai = main.goblin_ai
	verdict("A1 часы партии", absf(float(main.game_clock()) - T) < 5.0, "%.1f" % float(main.game_clock()))
	verdict("A2 видимые часы", absf(float(main.get("_match_clock")) - T) < 5.0, "%.1f" % float(main.get("_match_clock")))
	verdict("B1 мир красного окончен", bool(ai.get("_peace_over")))
	verdict("B2 таймер мира красного", float(ai.get("_peace_timer")) >= T - 1.0, "%.1f" % float(ai.get("_peace_timer")))
	verdict("C1 часы орды", float(gai.get("clock")) >= T - 1.0, "%.1f" % float(gai.get("clock")))
	verdict("C2 фаза орды — война", String(gai.get("phase")) == "war", String(gai.get("phase")))
	verdict("C3 номер волны", int(gai.get("_wave_seq")) == 4, str(gai.get("_wave_seq")))

	# Старый файл: без новых ключей — фазы из часов партии
	var old_state: Dictionary = state.duplicate(true)
	(old_state["meta"] as Dictionary).erase("phases")
	(old_state["meta"] as Dictionary).erase("match_clock")
	await _reboot(old_state)
	ai = main.enemy_ai
	gai = main.goblin_ai
	verdict("D1 старый слепок: мир красного окончен по часам", bool(ai.get("_peace_over")))
	verdict("D2 старый слепок: часы орды по часам партии", float(gai.get("clock")) >= T - 1.0, "%.1f" % float(gai.get("clock")))
	verdict("D3 старый слепок: видимые часы", absf(float(main.get("_match_clock")) - T) < 5.0)
	_finish()
