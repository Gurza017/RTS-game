extends Node
## ЗОНД A/B ЦВЕТА ИИ (ТЗ 24.11.2026, п. 1): тот же сейв, цвет противника
## подменяется аргументом color=. Меряет кадр по стене и физкадр после 5 с
## разгона. Логика по цвету не ветвится — разница должна быть в шуме.
##   <godot> --path . res://qa_color_ab/Probe.tscn -- slot=4 color=Red sec=40
const _Save := preload("res://scripts/SaveLoadManager.gd")
var slot := 4
var color := ""
var sec := 40.0
var _t0 := -1.0
var _frames := 0
var _sum := 0.0
var _worst := 0.0
var _last := 0
var _phys_sum := 0.0
var _phys_n := 0
var _wall0 := 0
var is_driver := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("color="): color = s.substr(6)
		elif s.begins_with("sec="): sec = float(s.substr(4))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	if color != "":
		GameManager.ai_color = color
	var drv: Node = load("res://qa_color_ab/Probe.gd").new()
	drv.set("is_driver", true)
	drv.set("sec", sec)
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	var now := Time.get_ticks_usec()
	var t: float = Unit.game_sec
	if _t0 < 0.0:
		_t0 = t
		_last = now
		print("ЗОНД: цвет ИИ %s, бойцов %d" % [GameManager.ai_color, GameManager._live_units.size()])
		return
	var dt := float(now - _last) / 1000.0
	_last = now
	if t - _t0 > 5.0:
		_frames += 1
		_sum += dt
		_worst = maxf(_worst, dt)
	if t - _t0 >= sec or Time.get_ticks_msec() - _wall0 > 400000:
		print("ИТОГ цвет %s: кадров %d, средний кадр %.2f мс (%.0f FPS), худший %.1f мс, физкадр %.2f мс" % [
			GameManager.ai_color, _frames, _sum / maxf(_frames, 1), 1000.0 * _frames / maxf(_sum, 1.0), _worst,
			_phys_sum / maxf(_phys_n, 1)])
		get_tree().quit()

func _physics_process(_d: float) -> void:
	if not is_driver or GameManager.main == null:
		return
	var p: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	if _t0 >= 0.0 and Unit.game_sec - _t0 > 5.0:
		_phys_sum += p
		_phys_n += 1
