extends Node
## ЗОНД: вылет .exe 02.11.2026 21:33 — ящик оборвался на «autosave_begin».
## Поднимает партию из сохранения (save=), даёт ей жить и каждые gap= с
## снимает автосейв cycles= раз ДВУМЯ путями:
##   mode=thread — как было: слепок на главном потоке, var_to_bytes И запись
##                 в фоновом Thread (старый Autosave._worker);
##   mode=main   — как стало: байты на главном потоке, в потоке только запись.
## Крах процесса = воспроизведение. Строки — с flush.
##   godot --headless --path . res://qa_crash1102/Auto.tscn -- save=<путь> mode=thread cycles=30 gap=1.0 out=<путь>
const _Save := preload("res://scripts/SaveLoadManager.gd")
const OUT_PATH := "user://qa_saves/crash_auto.tts"
var _save := "user://autosave.tts"
var _mode := "thread"
var _cycles := 30
var _gap := 1.0
var _out := ""
var _log: FileAccess = null
var main = null
var _threads: Array = []

func _note(line: String) -> void:
	var s := "[%7.1f с] %s" % [Time.get_ticks_msec() / 1000.0, line]
	print(s)
	if _log != null:
		_log.store_line(s)
		_log.flush()

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("save="): _save = s.substr(5)
		elif s.begins_with("mode="): _mode = s.substr(5)
		elif s.begins_with("cycles="): _cycles = int(s.substr(7))
		elif s.begins_with("gap="): _gap = float(s.substr(4))
		elif s.begins_with("out="): _out = s.substr(4)
	if _out != "":
		_log = FileAccess.open(_out, FileAccess.WRITE)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://qa_saves"))
	call_deferred("_run")

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _worker_old(state: Dictionary) -> String:
	return _Save.write_bytes(OUT_PATH, _Save.encode_state(state))

func _worker_new(bytes: PackedByteArray) -> String:
	return _Save.write_bytes(OUT_PATH, bytes)

func _run() -> void:
	var f := FileAccess.open(_save, FileAccess.READ)
	if f == null:
		_note("нет файла " + _save)
		get_tree().quit(2)
		return
	f.get_32(); f.get_32(); f.get_32()
	var state: Dictionary = f.get_var(false)
	f.close()
	_note("слепок прочитан: ключей %d" % state.size())
	GameManager.pending_load = state
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	if main.get("autosave") != null:
		(main.get("autosave") as Node).set_process(false)
	_note("партия поднята: бойцов %d, отрядов %d, режим %s" % [
		GameManager._live_units.size(), GameManager.squads.size(), _mode])
	for i in range(_cycles):
		await pframes(int(maxf(_gap * 60.0, 1.0)))
		var t0: int = Time.get_ticks_usec()
		var st: Dictionary = _Save.capture(main)
		var t1: int = Time.get_ticks_usec()
		var th := Thread.new()
		if _mode == "thread":
			th.start(_worker_old.bind(st))
		else:
			var bytes: PackedByteArray = _Save.encode_state(st)
			st = {}
			th.start(_worker_new.bind(bytes))
		_threads.append(th)
		_note("цикл %d: слепок %d мкс (+код %d мкс на главном), поток пущен; бойцов %d" % [
			i + 1, t1 - t0, Time.get_ticks_usec() - t1, GameManager._live_units.size()])
		# Добираем завершённые потоки, не дожидаясь: как в игре
		for k in range(_threads.size() - 1, -1, -1):
			var t: Thread = _threads[k]
			if not t.is_alive():
				var err: String = String(t.wait_to_finish())
				if err != "":
					_note("  ошибка записи: " + err)
				_threads.remove_at(k)
	for t in _threads:
		(t as Thread).wait_to_finish()
	_note("=== ЗОНД ДОШЁЛ ДО КОНЦА: %d циклов, режим %s, вылета нет ===" % [_cycles, _mode])
	get_tree().quit(0)
