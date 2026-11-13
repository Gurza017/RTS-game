extends Node
## ЗОНД: вылет .exe 02.11.2026. Телеметрия показала: процесс умер в первые
## 10 с НОВОЙ партии, начатой поверх живой (4000 бойцов, 5000 тел). Зонд
## повторяет путь: слепок → партия run= с → restart_game() (настоящий
## reload_current_scene) → run= с → … cycles= раз. Строки — с flush.
##   godot --headless --path . res://qa_crash1102/Probe.tscn -- save=<путь> run=40 cycles=3 out=<путь> [mode=restart|load|menu]
var _save := "user://autosave.tts"
var _run := 40.0
var _cycles := 3
var _out := ""
var _mode := "restart"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("save="): _save = s.substr(5)
		elif s.begins_with("run="): _run = float(s.substr(4))
		elif s.begins_with("cycles="): _cycles = int(s.substr(7))
		elif s.begins_with("out="): _out = s.substr(4)
		elif s.begins_with("mode="): _mode = s.substr(5)
	var d := Node.new()
	d.name = "CrashDriver"
	d.set_script(load("res://qa_crash1102/Driver.gd"))
	d.set("save_path", _save)
	d.set("run_sec", _run)
	d.set("cycles", _cycles)
	d.set("out_path", _out)
	d.set("mode", _mode)
	get_tree().root.call_deferred("add_child", d)
