extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ЧЁРНЫЙ ЯЩИК ПАРТИИ (ТЗ 02.11.2026, ручка perf_config.black_box)
## ═══════════════════════════════════════════════════════════════════════════
## Лог .exe (logs/exe/godot.log) в релизной сборке пишется БУФЕРОМ: движок
## сбрасывает его на диск только на ошибке, и при нативном вылете хвост
## теряется — оба вылета (01.11 на 85-й минуте, 02.11 через 10 с после новой
## партии) оставили лог, оборванный за минуты до конца. Здесь — одна короткая
## строка раз в BEAT_SEC стены и метки событий (новая партия, загрузка,
## автосейв, выход), КАЖДАЯ с flush: последняя строка на диске — это последняя
## секунда живого процесса. Файл — user://logs/exe/blackbox.txt, при открытии
## больше MAX_BYTES начинается заново (прежний — blackbox_prev.txt).
const PATH := "user://logs/exe/blackbox.txt"
const PREV := "user://logs/exe/blackbox_prev.txt"
const MAX_BYTES := 4 * 1024 * 1024
const BEAT_SEC := 1.0

static var _f: FileAccess = null
static var _beat_t: float = 0.0
static var _opened: bool = false

static func _open() -> void:
	if _opened:
		return
	_opened = true
	# Стенды (res://qa_*) пишут в тот же user:// — ящик партии владельца не трогаем
	for a in OS.get_cmdline_args():
		if String(a).begins_with("res://qa_"):
			return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://logs/exe"))
	if FileAccess.file_exists(PATH):
		var old := FileAccess.open(PATH, FileAccess.READ)
		var big: bool = old != null and old.get_length() > MAX_BYTES
		if old != null:
			old.close()
		if big:
			DirAccess.rename_absolute(ProjectSettings.globalize_path(PATH), ProjectSettings.globalize_path(PREV))
	_f = FileAccess.open(PATH, FileAccess.READ_WRITE) if FileAccess.file_exists(PATH) \
		else FileAccess.open(PATH, FileAccess.WRITE)
	if _f != null:
		_f.seek_end()
		_line("=== процесс %d, %s, %s ===" % [OS.get_process_id(),
			Time.get_datetime_string_from_system(false, true), OS.get_name()])

static func _line(s: String) -> void:
	if _f == null:
		return
	_f.store_line("%s %s" % [Time.get_time_string_from_system(), s])
	_f.flush()

## Метка события: «new_match», «load», «restart», «menu», «quit», «autosave_begin/end»…
static func mark(tag: String) -> void:
	if not _Opt.black_box:
		return
	_open()
	_line("# " + tag)

## Пульс из GameManager._process: раз в BEAT_SEC — часы, бойцы, отряды, тела, память
static func beat(delta: float) -> void:
	if not _Opt.black_box:
		return
	_beat_t -= delta
	if _beat_t > 0.0:
		return
	_beat_t = BEAT_SEC
	_open()
	var m = GameManager.main
	var clk: float = -1.0
	if m != null and is_instance_valid(m) and m.has_method("game_clock"):
		clk = float(m.call("game_clock"))
	# node/orph/res (разбор лога .exe 13.11.2026): obj рос ~440/мин при вдвое
	# меньшей армии — что копится, узлы, сироты вне дерева или ресурсы;
	# MEMORY_STATIC в релизном шаблоне — ноль, память процесса — get_static_memory_usage
	_line("t=%.0f g=%.0f fps=%d units=%d squads=%d corpses=%d mem=%dMB obj=%d node=%d orph=%d res=%d" % [clk, Unit.game_sec,
		int(Engine.get_frames_per_second()), GameManager._live_units.size(), GameManager.squads.size(),
		GameManager.corpses.count() if GameManager.corpses != null else -1,
		int(maxf(Performance.get_monitor(Performance.MEMORY_STATIC), float(OS.get_static_memory_usage())) / 1048576.0),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))])

const _Opt := preload("res://scripts/perf_config.gd")
