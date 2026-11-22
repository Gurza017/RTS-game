extends Node

## ЗОНД qa_idle/Jit — покадровая трасса рабочего, дрожащего у ресурса (ТЗ 22.11.2026, Б3)
##   <godot> --headless --path . res://qa_idle/Jit.tscn -- slot=1 x=-132.3 z=-47.4
const _Save := preload("res://scripts/SaveLoadManager.gd")

var slot := 1
var px := -132.3
var pz := -47.4
var worker := false
var _u: Node = null
var _f := 0
var _last := Vector3.ZERO
var _hist: Dictionary = {}
var pick_near := false

func _ready() -> void:
	if worker:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("x="): px = float(s.substr(2))
		elif s.begins_with("z="): pz = float(s.substr(2))
		elif s == "near=1": pick_near = true
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	if err != "":
		get_tree().quit(1)
		return
	var w := Node.new()
	w.set_script(load("res://qa_idle/Jit.gd"))
	w.set("worker", true)
	w.set("px", px)
	w.set("pz", pz)
	w.set("pick_near", pick_near)
	get_tree().root.add_child.call_deferred(w)

func _physics_process(_d: float) -> void:
	if not worker or GameManager.main == null:
		return
	_f += 1
	if _f >= 2200 and _f < 2380:
		for u in GameManager._live_units:
			if u != null and is_instance_valid(u) and u is Worker:
				var iid: int = u.get_instance_id()
				var h: Array = _hist.get(iid, [])
				h.append(u.position)
				_hist[iid] = h
	if _f == 2380:
		var best: float = 0.0
		for iid in _hist:
			var h: Array = _hist[iid]
			var path: float = 0.0
			for i in range(1, h.size()):
				path += ((h[i] as Vector3) - (h[i - 1] as Vector3)).length()
			var disp: float = ((h[-1] as Vector3) - (h[0] as Vector3)).length()
			var sc: float = path - disp * 3.0
			if pick_near:
				var u2 = instance_from_id(iid)
				if u2 == null or Vector2(u2.position.x - px, u2.position.z - pz).length() > 3.0:
					continue
			if sc > best:
				best = sc
				_u = instance_from_id(iid)
		print("JIT выбран рабочий, путь−3×смещение %.2f м" % best)
		if _u != null:
			_last = _u.position
	if _f > 2380 and _f <= 2560 and _u != null and is_instance_valid(_u):
		var w: Worker = _u
		var p: Vector3 = w.position
		var gt = w.gather_target
		var gd: float = -1.0
		var push := Vector3.ZERO
		if gt != null and is_instance_valid(gt):
			gd = Vector2(p.x - gt.global_position.x, p.z - gt.global_position.z).length()
			push = gt.outward_push(p)
		print("JIT f=%d st=%d pos=(%.3f,%.3f) d=%.3f mt=(%.2f,%.2f) toSlot=%.2f slot=%s res=%.2f push=(%.2f,%.2f) gt=%s" % [_f, w.state,
			p.x, p.z, (p - _last).length(), w.move_target.x, w.move_target.z,
			Vector2(w.move_target.x - p.x, w.move_target.z - p.z).length(), str(w._gather_slot_valid), gd, push.x, push.z,
			str(gt.name) if gt != null and is_instance_valid(gt) else "-"])
		_last = p
	if _f > 2560:
		get_tree().quit()
