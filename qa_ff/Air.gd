extends Node

## ЗОНД qa_ff/Probe — «свои бьют своих» на сейве владельца (ТЗ 21.11.2026 вечер)
## Грузит слот штатным путём (как qa_frame_split/Party), headless, раз в секунду
## считает живых бойцов, у которых цель удара — СВОЙ (та же сторона), по
## стороне/роду/состоянию, и печатает примеры (отряд, ветка _pa_tag, кто цель).
##   <godot> --headless --path . res://qa_ff/Probe.tscn -- slot=N sec=S
const _Save := preload("res://scripts/SaveLoadManager.gd")

var slot := 4
var sec := 60.0

var worker := false

func _ready() -> void:
	if worker:
		_start_timers()
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	print("ЗОНД ff: слот %d «%s»" % [slot, _Save.saved_name(slot)])
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД ff: не загружен — %s" % err)
		get_tree().quit(1)
		return
	# Узел сцены уходит при смене сцены — сэмплер живёт отдельным узлом в корне
	var w := Node.new()
	w.set_script(load("res://qa_ff/Air.gd"))
	w.set("worker", true)
	w.set("sec", sec)
	w.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(w)

func _start_timers() -> void:
	var t := Timer.new()
	t.wait_time = 1.0
	t.process_mode = Node.PROCESS_MODE_ALWAYS
	t.timeout.connect(_sample)
	t.autostart = true
	add_child(t)
	var dog := Timer.new()
	dog.wait_time = sec
	dog.one_shot = true
	dog.autostart = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.timeout.connect(_done)
	add_child(dog)

var _n := 0
var _tot: Dictionary = {}
var _air: Dictionary = {}
var _ex: Array = []

func _sample() -> void:
	_n += 1
	if GameManager.main == null:
		return
	var cnt: Dictionary = {}
	var air: Dictionary = {}
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un.is_dead():
			continue
		var tg = un.attack_target
		if tg == null or not is_instance_valid(tg):
			continue
		var tf: int = int(tg.get("faction")) if tg.get("faction") != null else -1
		if tf != un.faction:
			# «Бьют воздух»: рукопашник в ATTACKING стоит, а цель-боец дальше длины оружия + 2 м
			if tg is Unit and un.state == Unit.State.ATTACKING and un.attack_range < 5.0 					and not un.moved_recently() and un.position.distance_to((tg as Unit).position) > un.attack_range + 2.0:
				var ka := "фр%d %s" % [un.faction, un.stat_id]
				air[ka] = int(air.get(ka, 0)) + 1
				if _ex.size() < 40 and _n % 7 == 3:
					var tu := tg as Unit
					_ex.append("t=%.0f фр%d %s sid=%d стойка=%s tag=%s d=%.1f rng=%.1f atk_timer=%.2f anim=%s → %s sid=%d st=%d box=%s" % [Unit.game_sec, un.faction, un.stat_id, un.squad_id,
						str(un.stance), str(un.get("_pa_tag")), un.position.distance_to(tu.position), un.attack_range, float(un.get("_attack_timer")),
						str(un.get("_anim_name")), tu.stat_id, tu.squad_id, tu.state, str(un.get("_box_hold"))])
			continue
		var key := "фр%d %s st%d" % [un.faction, un.stat_id, un.state]
		cnt[key] = int(cnt.get(key, 0)) + 1
		if _ex.size() < 30 and _n % 5 == 1:
			_ex.append("t=%.0f фр%d %s sid=%d st=%d → %s sid=%s d=%.1f tag=%s" % [Unit.game_sec, un.faction, un.stat_id, un.squad_id, un.state,
				str(tg.get("stat_id")) if tg is Unit else tg.name, str(tg.get("squad_id")), un.position.distance_to(tg.position), str(un.get("_pa_tag"))])
	for k in cnt:
		_tot[k] = int(_tot.get(k, 0)) + int(cnt[k])
	for k2 in air:
		_air[k2] = int(_air.get(k2, 0)) + int(air[k2])
	if _n % 10 == 0:
		print("ЗОНД ff t=%.0f своих-целей: %s | бьют воздух: %s" % [Unit.game_sec, str(cnt), str(air)])

func _done() -> void:
	print("ЗОНД ff ИТОГ (бойце-секунд по сторона/род/состояние): %s" % str(_tot))
	print("ЗОНД ff ИТОГ воздух (бойце-секунд, стоят в ATTACKING с целью дальше оружия+2 м): %s" % str(_air))
	for e in _ex:
		print("   ", e)
	get_tree().quit()
