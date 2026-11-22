extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: НАСТОЯЩАЯ ПАРТИЯ ИЗ СЕЙВА ПОД ГЛУБОКОЙ ТЕЛЕМЕТРИЕЙ (17.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Грузит слот штатным путём (SaveLoadManager.request_load → смена сцены на
## Main), поэтому Main — ТЕКУЩАЯ сцена, и TelemetryLogger пишет файл
## user://performance_log_*.json с полями telemetry_deep (sec/sys/orders/
## scans/tgt). Вердиктов нет: измеритель. Через sec секунд стены — выход.
## Оконный (в headless отрисовки нет):
##   <godot> --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_frame_split/Party.tscn -- bg=1 slot=3 sec=420 [vsync=1]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
static var _prof_f0: int = 0

func _ready() -> void:
	var slot := 3
	var sec := 420.0
	var vsync := false
	# stacks=1 — цепочки вызовов безымянных приказов и сбросов цели
	# (perf_config.cmd_other_stacks, каждый 7-й), копилка чистится на from-й
	# секунде стены (чтобы в отчёт шёл только замес) и печатается на выходе
	var stacks := false
	var from_sec := 0.0
	# am=horde|red — на at-й секунде стены вся армия игрока получает [A] на базу
	# орды / красного (штурм под [A], ТЗ 19.11.2026: сейва той минуты нет)
	var am := ""
	var am_at := 20.0
	# hide=hud|minimap|all — через 8 с стены прячет интерфейс (чей хвост кадра?)
	var hide := ""
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
		elif s == "vsync=1": vsync = true
		elif s == "stacks=1": stacks = true
		elif s.begins_with("from="): from_sec = float(s.substr(5))
		elif s.begins_with("am="): am = s.substr(3)
		elif s.begins_with("hide="): hide = s.substr(5)
		elif s.begins_with("at="): am_at = float(s.substr(3))
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	if not vsync:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	# Сейвы владельца, а не user://qa_saves/ (туда SaveLoadManager уводит стенды)
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	# Слепок прочитан — каталог обратно: автосейв зонда не должен затереть сейв владельца
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот %d не загружен — %s" % [slot, err])
		get_tree().quit(1)
		return
	# Сторож живёт на корне: сцена зонда уходит при смене сцены
	var dog := Timer.new()
	dog.wait_time = sec
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(dog)
	if hide != "":
		var ht := Timer.new()
		ht.wait_time = 8.0
		ht.one_shot = true
		ht.ignore_time_scale = true
		ht.autostart = true
		ht.timeout.connect(func():
			var mn = GameManager.main
			if mn == null:
				return
			for nm in hide.split(","):
				var nd = mn.get(nm)
				if nd == null:
					nd = GameManager.get(nm)
				if nd == null:
					nd = mn.get_node_or_null(nm)
				if nd == null:
					print("ЗОНД: узла %s нет" % nm)
					continue
				if nd != null and is_instance_valid(nd):
					if "visible" in nd:
						nd.visible = false
					nd.process_mode = Node.PROCESS_MODE_DISABLED
			print("ЗОНД: спрятано — %s" % hide))
		get_tree().root.add_child.call_deferred(ht)
	if stacks:
		_Opt.cmd_other_stacks = true
		if from_sec > 0.0:
			var cut := Timer.new()
			cut.wait_time = from_sec
			cut.one_shot = true
			cut.ignore_time_scale = true
			cut.autostart = true
			cut.process_mode = Node.PROCESS_MODE_ALWAYS
			cut.timeout.connect(func():
				_Opt.prof_reset()
				_prof_f0 = Engine.get_physics_frames()
				_Opt.cmd_stacks.clear()
				print("ЗОНД: копилка цепочек очищена на %d-й с" % int(from_sec)))
			get_tree().root.add_child.call_deferred(cut)
	if am != "":
		var amt := Timer.new()
		amt.wait_time = am_at
		amt.one_shot = true
		amt.ignore_time_scale = true
		amt.autostart = true
		amt.process_mode = Node.PROCESS_MODE_ALWAYS
		amt.timeout.connect(func():
			var mn = amt.get_tree().current_scene
			var sm = mn.selection_manager
			var all: Array = []
			var nsq := 0
			for key in GameManager.squads.keys():
				var sq: Dictionary = GameManager.squads[key]
				if int(sq.get("faction", -1)) != 0:
					continue
				var had := false
				for m in (sq.get("members", []) as Array):
					if is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
						all.append(m)
						had = true
				if had: nsq += 1
			sm.select_units(all)
			var p: Vector3 = mn.goblin_village_center() if am == "horde" else mn.ENEMY_BASE_ANCHOR
			p.y = 0.0
			sm.set_attack_move_armed(true)
			sm.order_at_world(p, true)
			print("ЗОНД: [A] армией игрока (%d отрядов, %d бойцов) на %s (%.0f, %.0f)" % [nsq, all.size(), am, p.x, p.z]))
		get_tree().root.add_child.call_deferred(amt)
	dog.timeout.connect(func():
		if stacks:
			var rows: Array = []
			var total := 0
			for k in _Opt.cmd_stacks:
				rows.append([k, int(_Opt.cmd_stacks[k])])
				total += int(_Opt.cmd_stacks[k])
			rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
			print("ЦЕПОЧКИ (выборка каждого 7-го, всего %d):" % total)
			for i in range(mini(600, rows.size())):
				print("  %5d  %s" % [int(rows[i][1]), String(rows[i][0])])
		# Профиль тика по веткам (knob=profile_physics:1; копилка чистится на
		# from-й секунде вместе с цепочками): мс на физкадр, вызовов на кадр
		if _Opt.profile_physics:
			var pf: int = maxi(Engine.get_physics_frames() - _prof_f0, 1)
			print("ПРОФИЛЬ ТИКА (физкадров %d; доли — только ранжирование):" % pf)
			var pr: Array = _Opt.prof_report()
			for i in range(mini(45, pr.size())):
				print("  %-28s %7.3f мс/кадр  %8.1f вызовов/кадр  %7.2f мкс/вызов  пик %.1f мс" % [String(pr[i][0]),
					float(pr[i][1]) * 0.001 / float(pf), float(pr[i][2]) / float(pf), float(pr[i][3]), float(pr[i][4]) * 0.001])
			var sr: Array = _Opt.sys_report()
			print("ПОДСИСТЕМЫ (sys_meter, мс всего): %s" % str(sr.slice(0, 40)))
		var fs: Array = load("res://scripts/TelemetryLogger.gd").fw_stat
		var fn: float = maxf(float(fs[0]), 1.0)
		print("ХВОСТ КАДРА: кадров %d, средний хвост %.2f мс, с хвостом > 5 мс — %.0f %%, средняя отрисовка %.2f мс" % [int(fs[0]), float(fs[1]) / fn * 0.001, 100.0 * float(fs[2]) / fn, float(fs[3]) / fn * 0.001])
		print("ЗОНД: %d с прошло, выход" % int(sec))
		dog.get_tree().quit())
	dog.autostart = true
	print("ЗОНД: слот %d, партия на %d с" % [slot, int(sec)])
