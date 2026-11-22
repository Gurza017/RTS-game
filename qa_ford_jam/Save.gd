extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ЗАТОР У БРОДА» НА СЕЙВЕ ВЛАДЕЛЬЦА
## ═══════════════════════════════════════════════════════════════════════════
## Грузит слот штатным путём (user://save_N.tts, только чтение), печатает
## раскладку армии игрока относительно брода; при am=1 на 3-й секунде выделяет
## все боевые отряды игрока на своём (западном) берегу и даёт [A] одной группой
## (SelectionManager.order_at_world(dest, true)) в точку в BEYOND м за бродом.
## Дальше — измеритель JamMeter (см. qa_ford_jam/JamMeter.gd).
##   <godot> --headless --path . res://qa_ford_jam/Save.tscn -- slot=1 [am=1]
##     [sec=180] [speed=2] [beyond=60] [dz=0] [dump=40,90] [knob=имя:значение]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _OptS := preload("res://scripts/perf_config.gd")

var slot := 1
var sec := 180.0
var speed := 2.0
var am := false
var beyond := 60.0
var dz := 0.0
var dumps: Array = [40, 90]
var is_driver := false
var _t0 := -1.0
var _next := 0.0
var _am_done := false
var _laid := false
var _wall0 := 0
var _jm = null
var _h_units: Array = []
var _h_sids: Array = []
var _g_units: Array = []

func _ready() -> void:
	if is_driver:
		process_mode = Node.PROCESS_MODE_ALWAYS
		_wall0 = Time.get_ticks_msec()
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
		elif s.begins_with("speed="): speed = float(s.substr(6))
		elif s.begins_with("beyond="): beyond = float(s.substr(7))
		elif s.begins_with("dz="): dz = float(s.substr(3))
		elif s == "am=1": am = true
		elif s.begins_with("dump="):
			dumps = []
			for q in s.substr(5).split(","):
				dumps.append(int(q))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот %d не загружен — %s" % [slot, err])
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_ford_jam/Save.gd").new()
	for k in ["slot", "sec", "speed", "am", "beyond", "dz", "dumps"]:
		drv.set(k, get(k))
	drv.set("is_driver", true)
	get_tree().root.add_child.call_deferred(drv)

func _layout() -> void:
	var main = GameManager.main
	var band: float = float(main.RIVER_HALF_W) + float(main.RIVER_BANK)
	var rows: Array = []
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq.get("faction", -1)) != Constants.FACTION_PLAYER:
			continue
		var al: Array = []
		for m in (sq["members"] as Array):
			if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and (m as Unit).is_combatant():
				al.append(m)
		if al.is_empty():
			continue
		var c: Vector2 = GameManager.squad_centre_xz(int(sid))
		if c == Vector2.INF:
			continue
		rows.append([int(sid), String(sq.get("type", "")), al.size(), c, String((al[0] as Unit).stance)])
		# В [A] идут отряды своего берега в 150 м от брода и те, что в русле
		var rx: float = main.river_x(c.y)
		if c.x < rx + band and Vector2(c.x - main.river_x(float(main.FORD_Z)), c.y - float(main.FORD_Z)).length() < 150.0 \
				and not GameManager.squad_no_control(int(sid)):
			_h_sids.append(int(sid))
			_h_units.append_array(al)
	rows.sort_custom(func(a, b): return (a[3] as Vector2).x < (b[3] as Vector2).x)
	print("ЗОНД: сейв %d загружен, боевых отрядов игрока %d, в приказ пойдут %d (бойцов %d); брод x=%.1f z=%.1f" % [
		slot, rows.size(), _h_sids.size(), _h_units.size(), main.river_x(float(main.FORD_Z)), float(main.FORD_Z)])
	for r in rows:
		print("    отряд %d %s ×%d центр (%.0f, %.0f) стойка %s%s" % [int(r[0]), String(r[1]), int(r[2]),
			(r[3] as Vector2).x, (r[3] as Vector2).y, String(r[4]), "" if _h_sids.has(int(r[0])) else "  — вне приказа"])
	var gx: Dictionary = {}
	for f in [Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]:
		for u in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
				_g_units.append(u)
				var k: String = "ф%d x%d z%d" % [f, int(floor((u as Unit).global_position.x / 40.0)) * 40, int(floor((u as Unit).global_position.z / 40.0)) * 40]
				gx[k] = int(gx.get(k, 0)) + 1
	var keys: Array = gx.keys()
	keys.sort_custom(func(a, b): return int(gx[a]) > int(gx[b]))
	var top: PackedStringArray = PackedStringArray()
	for k2 in keys.slice(0, 14):
		top.append("%s:%d" % [String(k2), int(gx[k2])])
	print("    чужие по клеткам 40 м: %s" % ", ".join(top))

func _physics_process(_d: float) -> void:
	if not is_driver or GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	if Engine.time_scale != speed:
		Engine.time_scale = speed
	var t: float = Unit.game_sec
	if _t0 < 0.0:
		_t0 = t
		return
	# Раскладка — через 2 с игры: отряды сейва встают порциями по кадрам
	if not _laid:
		if t - _t0 < 2.0:
			return
		_laid = true
		_layout()
		if not am or _h_sids.is_empty():
			get_tree().quit()
		return
	var main = GameManager.main
	if not _am_done and t - _t0 > 3.0:
		_am_done = true
		var sm = main.selection_manager
		var men: Array = []
		for u in _h_units:
			if is_instance_valid(u) and not (u as Unit).is_dead():
				men.append(u)
		sm.select_units(men)
		var fz: float = float(main.FORD_Z)
		var dest := Vector3(main.river_x(fz) + float(main.RIVER_HALF_W) + float(main.RIVER_BANK) + beyond, 0.0, fz + dz)
		var ok: bool = sm.order_at_world(dest, true)
		var sc = sm.squad_commander()
		print("ЗОНД: [A] в %s: принят=%s, отрядов в режиме %d из %d" % [str(dest), str(ok), int(sc.active_count), _h_sids.size()])
		_jm = load("res://qa_ford_jam/JamMeter.gd").new()
		_jm.setup(main, sc, _h_units, _h_sids, _g_units)
		_t0 = t
		_next = t + 5.0
		return
	if _jm != null and t >= _next:
		_next += 5.0
		var tt: float = roundf(t - _t0)
		_jm.sample(tt)
		if int(tt) % 10 == 0:
			_jm.line(tt)
		if dumps.has(int(tt)):
			_jm.dump(tt, true)
	if t - _t0 >= sec or Time.get_ticks_msec() - _wall0 > int(sec * 1000.0 * 6.0 / maxf(speed, 0.25)) + 240000:
		if _jm != null:
			_jm.dump(roundf(t - _t0), true)
			_jm.summary("save=%d" % slot)
		# knob=cmd_other_stacks:1 — кто бросает цель и кто шлёт приказы (цепочки)
		var stk: Dictionary = _OptS.cmd_stacks
		var ks: Array = stk.keys()
		ks.sort_custom(func(a, b): return int(stk[a]) > int(stk[b]))
		for k in ks.slice(0, 30):
			print("  ЦЕПОЧКА ×%d %s" % [int(stk[k]), String(k)])
		get_tree().quit()
