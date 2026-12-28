extends Node
## ОКОННЫЙ FPS НА СЕЙВЕ КООПА (вердиктов нет): камера на место боя, окна по 10 с
##   <godot> --path . --audio-driver Dummy --windowed --resolution 1920x1080 --position -5000,-5000
##       res://qa_m22_coop/Fps.tscn -- bg=1 slot=92 sec=40
const _SL := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
var _t0 := 0
var _st := 0
var slot := 92
var sec := 40.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("slot="): slot = int(String(a).substr(5))
		elif String(a).begins_with("sec="): sec = float(String(a).substr(4))
	get_tree().create_timer(170.0, true, false, true).timeout.connect(func(): print("СТОРОЖ"); get_tree().quit(2))
	call_deferred("_run")

func _run() -> void:
	_SL.SAVE_DIR = "user://qa_saves/"
	var st: Dictionary = _SL.load_state(slot)
	if st.is_empty():
		print("сейва нет"); get_tree().quit(1); return
	GameManager.pending_load = st
	var main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for i in range(40): await get_tree().process_frame
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_Opt.tick_meter = true
	await get_tree().create_timer(4.0).timeout
	for w in range(int(sec / 10.0)):
		# Камера — где больше всего дерущихся
		var best := Vector3.ZERO
		var bn := -1
		var fight: Array = GameManager._live_units.filter(func(u): return u != null and is_instance_valid(u) and not u.is_dead() and u.state == Unit.State.ATTACKING)
		for k in range(0, fight.size(), maxi(fight.size() / 25, 1)):
			var c: Vector3 = fight[k].global_position
			var n: int = fight.filter(func(u2): return u2.global_position.distance_squared_to(c) < 900.0).size()
			if n > bn:
				bn = n
				best = c
		if bn > 0: main._camera.jump_to(best, 30.0)
		_Opt.tick_reset()
		var ft: Array = []
		var last: int = Time.get_ticks_usec()
		var t0: int = last
		while Time.get_ticks_usec() - t0 < 10000000:
			await get_tree().process_frame
			var now: int = Time.get_ticks_usec()
			ft.append((now - last) * 0.001)
			last = now
		ft.sort()
		var bad: int = maxi(ft.size() / 100, 1)
		var s := 0.0
		for q in range(ft.size() - bad, ft.size()): s += ft[q]
		print("[FPS %d] средний %.0f, 1%% худших %.0f, худший кадр %.0f мс, кадров > 45 мс %d | тик %.1f мс | живых %d, бьются %d, в кадре боя %d" % [
			w + 1, ft.size() / 10.0, 1000.0 / (s / bad), ft[-1], ft.filter(func(x): return x > 45.0).size(), _Opt.tick_ms(), GameManager._live_units.size(), fight.size(), bn])
	get_tree().quit()
