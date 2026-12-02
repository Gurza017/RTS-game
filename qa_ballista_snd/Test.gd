extends Node
## СТЕНД: ВЫСТРЕЛ БАЛЛИСТЫ — ДВА СВИСТА ВРАЗНОБОЙ (01.12.2026, ручка ballista_whoosh)
##   A1 оба файла грузятся; A2 три башни в один миг — подряд разные файлы;
##   A3 за серию редких выстрелов звучат оба файла и порядок не строгое чередование
const _Opt := preload("res://scripts/perf_config.gd")
var _fail := 0

func verdict(name: String, ok: bool, info: String = "") -> void:
	if not ok:
		_fail += 1
	print("  ВЕРДИКТ %s: %s  — %s" % [name, "ПРОШЛО" if ok else "НЕ ПРОШЛО", info])

func _ready() -> void:
	get_tree().create_timer(120.0).timeout.connect(func():
		print("СТОРОЖ: таймаут"); get_tree().quit(1))
	await get_tree().process_frame
	var main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(30):
		await get_tree().process_frame
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	var files: Array = AudioManager.SFX_BANK["ballista_whoosh"]
	var loaded := 0
	for f in files:
		if AudioManager._stream(AudioManager.sfx_path(String(f))) != null:
			loaded += 1
	verdict("A1 оба файла свиста грузятся", loaded == 2, "%d из %d" % [loaded, files.size()])
	var at: Vector3 = AudioManager.march_focus()
	AudioManager.sfx_trace = true
	# Три башни «разом» — выстрелы в окне 0.1-0.2 с (окно категории 0.08)
	var burst: Array = []
	for i in range(3):
		AudioManager.sfx_play_trace.clear()
		AudioManager.play_3d("ballista_whoosh", at)
		if not AudioManager.sfx_play_trace.is_empty():
			burst.append(String(AudioManager.sfx_play_trace[0][1]))
		await get_tree().create_timer(0.12).timeout
	var diff: bool = burst.size() == 3 and burst[0] != burst[1] and burst[1] != burst[2]
	verdict("A2 три башни разом — соседние выстрелы разными файлами", diff, str(burst))
	# Редкие выстрелы (через 1.6 с) — случайный порядок, оба файла
	var seq: Array = []
	for i in range(10):
		await get_tree().create_timer(1.6).timeout
		AudioManager.sfx_play_trace.clear()
		AudioManager.play_3d("ballista_whoosh", at)
		if not AudioManager.sfx_play_trace.is_empty():
			seq.append(String(AudioManager.sfx_play_trace[0][1]).right(6))
	var both: bool = seq.has("01.mp3") and seq.has("02.mp3")
	var rep := false
	for i in range(1, seq.size()):
		if seq[i] == seq[i - 1]:
			rep = true
	verdict("A3 редкие выстрелы: звучат оба файла, порядок случайный (есть повтор подряд)", both and rep and seq.size() == 10, str(seq))
	print("═════ ИТОГ qa_ballista_snd: провалов: %d ═════" % _fail)
	get_tree().quit()
