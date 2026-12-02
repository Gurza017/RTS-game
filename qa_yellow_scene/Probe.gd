extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД 24.11.2026: СЦЕНА ВЛАДЕЛЬЦА С ЖЁЛТЫМИ (~43 FPS) — КУДА УХОДИТ КАДР
## ═══════════════════════════════════════════════════════════════════════════
## Грузит слот (save_4 / автосейв), камера — как в сейве, sec игровых секунд
## после 6 с разгона. Печатает: кадр по стене (средний, 95-й перцентиль,
## худший), честный тик армии (tick_meter), визуал (vis_meter), системы
## (sys_meter, мс на кадр) и состав сцены. Измеритель, вердиктов нет.
##   <godot> --path . res://qa_yellow_scene/Probe.tscn -- slot=4 sec=30 [knob=…]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
var slot := 4
var sec := 30.0
var is_driver := false
var _t0 := -1.0
var _last := 0
var _dts: PackedFloat32Array = PackedFloat32Array()
var _wall0 := 0
var _armed := false
var prof := false
## click=1 — цена кликов игрока: выделить всё, [A] в точку, ход в точку (ТЗ 28.11.2026)
var click := false
var _click_step := 0
var _click_at := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
		elif s == "prof=1": prof = true
		elif s == "click=1": click = true
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_yellow_scene/Probe.gd").new()
	drv.set("is_driver", true)
	drv.set("sec", sec)
	drv.set("prof", prof)
	drv.set("click", click)
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	if Time.get_ticks_msec() - _wall0 > 600000:
		get_tree().quit(2)
	var now := Time.get_ticks_usec()
	var t: float = Unit.game_sec
	if _t0 < 0.0:
		if t <= 0.0:
			return
		_t0 = t
		_last = now
		return
	var dt := float(now - _last) / 1000.0
	_last = now
	if t - _t0 < 6.0:
		return
	if not _armed:
		_armed = true
		_Opt.tick_meter = true
		_Opt.tick_reset()
		_Opt.vis_meter = true
		_Opt.vis_reset()
		_Opt.sys_meter = true
		_Opt.sys_reset()
		if prof:
			_Opt.profile_physics = true
			_Opt.prof_reset()
			_Opt.class_meter = true
		_report_scene()
		return
	_dts.append(dt)
	if click and t - _t0 >= 6.0 + 8.0 + float(_click_step) * 4.0 and _click_step < 9:
		_do_click()
	if t - _t0 >= 6.0 + sec:
		_finish()

func _do_click() -> void:
	var sm = GameManager.main.selection_manager
	var men: Array = []
	var cx := 0.0
	var cz := 0.0
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var uu := u as Unit
		if uu.faction != Constants.FACTION_PLAYER or uu is Worker:
			continue
		men.append(uu)
		cx += uu.global_position.x
		cz += uu.global_position.z
	if men.is_empty():
		_click_step = 99
		return
	cx /= float(men.size())
	cz /= float(men.size())
	var kind: int = _click_step % 3
	var t0 := Time.get_ticks_usec()
	var what := ""
	if kind == 0:
		sm._clear_selection()
		var ta := Time.get_ticks_usec()
		for n in men:
			sm._select(n)
		var tb := Time.get_ticks_usec()
		GameManager.on_selection_changed(sm.selected_units, true)
		what = "выделить всё (%d бойцов): снятие %.1f, _select %.1f, панель %.1f мс;" % [men.size(),
			float(ta - t0) / 1000.0, float(tb - ta) / 1000.0, float(Time.get_ticks_usec() - tb) / 1000.0]
	elif kind == 1:
		sm.order_at_world(Vector3(cx + 25.0, 0.0, cz + 10.0), true)
		what = "[A] в точку"
	else:
		sm.order_at_world(Vector3(cx - 15.0, 0.0, cz - 10.0), false)
		what = "ход в точку"
	print("[клик %d] %s: обработчик %.1f мс, отрядов выделено %d" % [_click_step, what,
		float(Time.get_ticks_usec() - t0) / 1000.0, sm.selected_squad_ids().size() if sm.has_method("selected_squad_ids") else -1])
	_click_step += 1

func _report_scene() -> void:
	var by: Dictionary = {}
	var mv := 0
	var at := 0
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var uu := u as Unit
		var k: int = uu.faction
		by[k] = int(by.get(k, 0)) + 1
		if uu.state == Unit.State.MOVING: mv += 1
		elif uu.state == Unit.State.ATTACKING: at += 1
	var cam: Camera3D = get_viewport().get_camera_3d()
	print("[сцена] игровое время %.0f с, живых по сторонам %s, идут %d, бьют %d, отрядов %d, трупов %d, окно %s, камера %s размер %.1f" % [
		Unit.game_sec, str(by), mv, at, GameManager.squads.size(),
		get_tree().get_nodes_in_group("corpses").size(), str(get_viewport().get_visible_rect().size),
		str(cam.global_position) if cam else "?", cam.size if cam else 0.0])

func _finish() -> void:
	var arr: Array = Array(_dts)
	arr.sort()
	var s := 0.0
	for x in arr: s += float(x)
	var n: int = arr.size()
	var avg: float = s / maxf(n, 1)
	var p95: float = float(arr[int(n * 0.95)]) if n > 0 else 0.0
	var tick_ms: float = float(_Opt._tick_usec) / 1000.0 / float(maxi(_Opt._tick_frames, 1))
	print("ИТОГ кадров %d: средний %.2f мс (%.0f FPS), 95%% %.1f мс, худший %.1f мс | тик армии %.2f мс/физкадр | визуал %.2f мс/кадр" % [
		n, avg, 1000.0 / maxf(avg, 0.01), p95, float(arr[n - 1]) if n > 0 else 0.0, tick_ms, _Opt.vis_ms()])
	print("  физкадр (монитор) %.2f мс, кадр отрисовки (монитор) %.2f мс, вызовов отрисовки %d, объектов %d" % [
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))])
	var rows: Array = _Opt.sys_report()
	var line := "  системы (мс на кадр):"
	var k := 0
	for r in rows:
		line += " %s=%.2f" % [String(r[0]), float(r[1]) / 1000.0 / float(maxi(n, 1))]
		k += 1
		if k >= 16: break
	print(line)
	if prof:
		var pl := "  ветки тика (мс на физкадр, ранжирование):"
		var nf: float = float(maxi(_Opt._tick_frames, 1))
		k = 0
		for r in _Opt.prof_report():
			pl += "
    %-28s %.3f мс, вызовов/кадр %.0f" % [String(r[0]), float(r[1]) / 1000.0 / nf, float(r[2]) / nf]
			k += 1
			if k >= 28: break
		print(pl)
		print("  классы: ", str(_Opt.class_report()).substr(0, 900))
	get_tree().quit()
