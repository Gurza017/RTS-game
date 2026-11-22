extends Node

## ЗОНД qa_idle/Probe — «стоят и не бьют» и дрожащие рабочие на сейве владельца
## (ТЗ 22.11.2026, п. Б3). Грузит слот штатным путём (как qa_ff/Probe), раз в
## секунду смотрит каждого живого бойца:
##   • ПРОСТОЙ: состояние IDLE (или ATTACKING без цели), не рабочий, не в
##     гарнизоне, не в панике, а чужой боец есть в досягаемости оружия + 1 м
##     (у стрелка — в дальности лука). Копит непрерывную длительность; кто
##     простоял ≥ 4 с — пример (сторона, род, отряд, стойка, ветка, замок, марш)
##   • ДРОЖЬ РАБОЧЕГО: за 3 с путь > 2.5 м, а смещение < 0.6 м
##   <godot> --headless --path . res://qa_idle/Probe.tscn -- slot=N sec=S
const _Save := preload("res://scripts/SaveLoadManager.gd")

var slot := 1
var sec := 120.0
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
	_Save.AUTOSAVE_PATH = "user://autosave.tts"
	print("ЗОНД idle: слот %d «%s»" % [slot, _Save.saved_name(slot)])
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД idle: не загружен — %s" % err)
		get_tree().quit(1)
		return
	var w := Node.new()
	w.set_script(load("res://qa_idle/Probe.gd"))
	w.set("worker", true)
	w.set("sec", sec)
	w.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(w)

func _start_timers() -> void:
	var t := Timer.new()
	t.wait_time = 0.5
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
var _idle_since: Dictionary = {}     # iid -> game_ms начала простоя
var _idle_long: Dictionary = {}      # ключ сторона/род -> бойце-образцов простоя ≥ 4 с
var _idle_any: Dictionary = {}
var _ex: Array = []
var _ex_seen: Dictionary = {}
var _wk: Dictionary = {}             # iid -> [[t, x, z], ...]
var _jit: Dictionary = {}            # iid -> образцов дрожи
var _jit_ex: Array = []
var _jit_t: Dictionary = {}

func _foe_in_reach(u: Unit) -> Node:
	if u._soa < 0:
		return null
	var r: float = u.attack_range + 1.0
	var f = GameManager.army.best_enemy(u._soa, r, 0.0)
	if f == null or not is_instance_valid(f):
		return null
	return f

func _sample() -> void:
	_n += 1
	if GameManager.main == null:
		return
	var now: int = Unit.game_ms()
	var live: Dictionary = {}
	for u0 in GameManager._live_units:
		if u0 == null or not is_instance_valid(u0):
			continue
		var u := u0 as Unit
		if u.is_dead() or u.garrisoned:
			continue
		var iid: int = u.get_instance_id()
		live[iid] = true
		if u is Worker:
			_worker_jitter(u, iid, now)
			continue
		if u.is_panicked() or u.retreating:
			_idle_since.erase(iid)
			continue
		var idle: bool = u.state == Unit.State.IDLE or (u.state == Unit.State.ATTACKING
			and (u.attack_target == null or not is_instance_valid(u.attack_target)))
		var foe: Node = _foe_in_reach(u) if idle else null
		if foe == null:
			_idle_since.erase(iid)
			continue
		var t0: int = int(_idle_since.get(iid, now))
		_idle_since[iid] = t0
		var key := "фр%d %s" % [u.faction, u.stat_id]
		_idle_any[key] = int(_idle_any.get(key, 0)) + 1
		if now - t0 >= 4000:
			_idle_long[key] = int(_idle_long.get(key, 0)) + 1
			if _ex.size() < 40 and not _ex_seen.has(u.squad_id):
				_ex_seen[u.squad_id] = true
				var sq: Variant = GameManager.squads.get(u.squad_id)
				var stance: String = str((sq as Dictionary).get("stance", "?")) if sq != null else "-"
				_ex.append("t=%.0f фр%d %s sid=%d st=%d стойка=%s простой %.1f с, враг %s в %.1f м (рука %.1f), lock=%s march=%s pending=%s am=%s tag=%s pos=(%.0f,%.0f)" % [
					Unit.game_sec, u.faction, u.stat_id, u.squad_id, u.state, stance, (now - t0) / 1000.0,
					str(foe.get("stat_id")), u.position.distance_to((foe as Node3D).position), u.attack_range,
					str(u.get("target_lock")), str(u.get("_march_pending")), str(u.get("_atk_pending")),
					str(u.get("_am_on")),
					str(u.get("_pa_tag")), u.position.x, u.position.z])
	for k in _idle_since.keys():
		if not live.has(k):
			_idle_since.erase(k)
	if _n % 20 == 0:
		print("ЗОНД idle t=%.0f простой (враг в досягаемости) сейчас: %s" % [Unit.game_sec, str(_idle_any)])

func _worker_jitter(u: Unit, iid: int, now: int) -> void:
	var h: Array = _wk.get(iid, [])
	h.append([now, u.position.x, u.position.z])
	while h.size() > 0 and now - int(h[0][0]) > 3000:
		h.pop_front()
	_wk[iid] = h
	if h.size() < 6:
		return
	var path: float = 0.0
	for i in range(1, h.size()):
		path += Vector2(float(h[i][1]) - float(h[i - 1][1]), float(h[i][2]) - float(h[i - 1][2])).length()
	var disp: float = Vector2(float(h[-1][1]) - float(h[0][1]), float(h[-1][2]) - float(h[0][2])).length()
	if path > 2.5 and disp < 0.6:
		_jit[iid] = int(_jit.get(iid, 0)) + 1
		var bk: int = int(Unit.game_sec / 10.0) * 10
		_jit_t[bk] = int(_jit_t.get(bk, 0)) + 1
		if _jit_ex.size() < 25 and int(_jit[iid]) == 3:
			_jit_ex.append("t=%.0f фр%d рабочий st=%d путь %.1f м за 3 с, смещение %.2f м, pos=(%.1f,%.1f) task=%s" % [
				Unit.game_sec, u.faction, u.state, path, disp, u.position.x, u.position.z, str(u.get("_task"))])

func _done() -> void:
	print("ЗОНД idle ИТОГ простой ≥ 4 с (бойце-образцов по 0.5 с): %s" % str(_idle_long))
	print("ЗОНД idle ИТОГ простой любой: %s" % str(_idle_any))
	for e in _ex:
		print("   ", e)
	print("ЗОНД idle ИТОГ рабочих с дрожью: %d (образцов %d)" % [_jit.size(), _sum(_jit)])
	print("ЗОНД idle дрожь по 10 с: %s" % str(_jit_t))
	for e in _jit_ex:
		print("   ", e)
	get_tree().quit()

static func _sum(d: Dictionary) -> int:
	var s := 0
	for k in d:
		s += int(d[k])
	return s
