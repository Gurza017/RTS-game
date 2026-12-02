extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: ЛУЧНИКИ ПОД [A] НА СЕЙВЕ ВЛАДЕЛЬЦА (ТЗ 22.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Грузит слот штатным путём (как qa_frame_split/Party), через at секунд стены
## даёт [A] всей армии игрока (who=all) или только стрелкам (who=archers) на
## базу красного (am=red) / орды (am=horde) / не даёт вовсе (am=none) и раз в
## 0.5 с ведёт учёт молчания стрелков (Diag.gd): доля стрелявших при враге в
## дальности, эпизоды молчания > 4 с с причиной. Вердиктов нет — измеритель.
##   <godot> --headless --path . res://qa_am_archers_mass/Save.tscn -- slot=6 sec=150 [am=red] [who=all] [at=5]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Diag := preload("res://qa_am_archers_mass/Diag.gd")

class Runner extends Node:
	var sec := 150.0
	var am := "red"
	var who := "all"
	var at := 5.0
	var diag = null
	var t0 := 0
	var given := false
	var phase_print := 0.0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		t0 = Time.get_ticks_msec()

	func _physics_process(_d: float) -> void:
		var mn = get_tree().current_scene
		if mn == null or not mn.has_method("goblin_village_center"):
			return
		var el: float = float(Time.get_ticks_msec() - t0) * 0.001
		if not given and el >= at:
			given = true
			_give(mn)
		if not given or diag == null:
			return
		if Engine.get_physics_frames() % 30 != 0:
			return
		var foes: Array = []
		for f in [1, 2]:
			for e in get_tree().get_nodes_in_group(Constants.unit_group(f)):
				if is_instance_valid(e) and not (e as Unit).is_dead() and not (e as Unit).garrisoned:
					foes.append(e)
		var blds: Array = []
		for g in Constants.enemy_building_groups(0):
			for b in get_tree().get_nodes_in_group(g):
				if is_instance_valid(b) and b is Building and not (b as Building).is_dead():
					blds.append(b)
		diag.sample(foes, blds)
		if el - phase_print >= 15.0:
			phase_print = el
			var st := {}
			for a in diag.archers:
				if is_instance_valid(a) and not (a as Unit).is_dead():
					var k: String = _Diag.state_name((a as Unit).state)
					st[k] = int(st.get(k, 0)) + 1
			print("  %5.0f с стены (игр. %.0f): стрелков %s, учёт: доля стрелявших %.0f %%, эпизодов %d, выстрелов %d (по постройкам %d), врагов %d, построек %d" % [
				el, Unit.game_sec, str(st), diag.fired_frac() * 100.0, diag.episodes, diag.shots_total, diag.shots_bld, foes.size(), blds.size()])
			_squads_line(foes, blds)

	## По отрядам стрелков: центр, до ближайшего врага / постройки, в [A] ли
	func _squads_line(foes: Array, blds: Array) -> void:
		var seen := {}
		for a in diag.archers:
			if not is_instance_valid(a) or (a as Unit).is_dead():
				continue
			var sid: int = (a as Unit).squad_id
			if seen.has(sid):
				continue
			seen[sid] = true
			var c: Vector2 = GameManager.squad_centre_xz(sid)
			if c == Vector2.INF:
				continue
			var be := INF
			for e in foes:
				var p: Vector3 = (e as Node3D).global_position
				be = minf(be, Vector2(p.x - c.x, p.z - c.y).length())
			var bb := INF
			for b in blds:
				var p2: Vector3 = (b as Node3D).global_position
				bb = minf(bb, Vector2(p2.x - c.x, p2.z - c.y).length() - (b as Building).ring_radius())
			var tgt := 0
			var n := 0
			for m in (GameManager.squads[sid]["members"] as Array):
				if is_instance_valid(m) and not (m as Unit).is_dead():
					n += 1
					if (m as Unit).attack_target != null and is_instance_valid((m as Unit).attack_target):
						tgt += 1
			print("      отр %d: %d чел., с целью %d, центр (%.0f, %.0f), до врага %.1f, до постройки %.1f, [A]=%s" % [
				sid, n, tgt, c.x, c.y, be, bb, str(GameManager.am_marching.has(sid))])

	func _give(mn) -> void:
		diag = _Diag.new()
		diag.silent_ms = 5500
		var all: Array = []
		var nsq := 0
		var arch_sq := 0
		for key in GameManager.squads.keys():
			var sq: Dictionary = GameManager.squads[key]
			if int(sq.get("faction", -1)) != 0:
				continue
			var had := false
			var is_arch := false
			for m in (sq.get("members", []) as Array):
				if is_instance_valid(m) and not (m as Unit).is_dead() and not (m as Unit).garrisoned:
					var u := m as Unit
					if u.stat_id == "archer":
						diag.archers.append(u)
						is_arch = true
					elif who == "archers":
						continue
					if u.stat_id == "worker":
						continue
					all.append(u)
					had = true
			if had: nsq += 1
			if is_arch: arch_sq += 1
		print("ЗОНД: армия игрока %d отрядов (стрелков %d отрядов, %d чел.), бойцов в приказе %d" % [nsq, arch_sq, diag.archers.size(), all.size()])
		for f in [1, 2]:
			var nb := 0
			var cpos := Vector3.ZERO
			for b in get_tree().get_nodes_in_group(Constants.building_group(f)):
				if is_instance_valid(b) and not (b as Building).is_dead():
					nb += 1
					cpos += (b as Node3D).global_position
			print("ЗОНД: сторона %d — бойцов %d, построек %d, центр построек (%.0f, %.0f)" % [f,
				get_tree().get_nodes_in_group(Constants.unit_group(f)).size(), nb,
				cpos.x / maxf(nb, 1), cpos.z / maxf(nb, 1)])
		if am == "none":
			return
		var sm = mn.selection_manager
		sm.select_units(all)
		var p: Vector3 = mn.goblin_village_center() if am == "horde" else mn.ENEMY_BASE_ANCHOR
		if am == "red":
			# Якорь базы на этой карте не совпадает с постройками — ближайшая
			# к армии крепость красного (иначе первая же его постройка)
			var cc := Vector3.ZERO
			for u0 in all:
				cc += (u0 as Node3D).global_position
			cc /= float(maxi(all.size(), 1))
			var bd := INF
			for b in get_tree().get_nodes_in_group(Constants.building_group(1)):
				if not is_instance_valid(b) or (b as Building).is_dead():
					continue
				var w: float = cc.distance_to((b as Node3D).global_position) - (500.0 if b is Castle else 0.0)
				if w < bd:
					bd = w
					p = (b as Node3D).global_position
		p.y = 0.0
		sm.set_attack_move_armed(true)
		sm.order_at_world(p, true)
		if sm.has_method("order_queue_flush"):
			sm.order_queue_flush()
		print("ЗОНД: [A] на %s (%.0f, %.0f)" % [am, p.x, p.z])

func _ready() -> void:
	var slot := 6
	var r := Runner.new()
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): r.sec = float(s.substr(4))
		elif s.begins_with("am="): r.am = s.substr(3)
		elif s.begins_with("who="): r.who = s.substr(4)
		elif s.begins_with("at="): r.at = float(s.substr(3))
		elif s == "src=1": Unit.dbg_order_src = true
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот %d не загружен — %s" % [slot, err])
		get_tree().quit(1)
		return
	get_tree().root.add_child.call_deferred(r)
	var dog := Timer.new()
	dog.wait_time = r.sec
	dog.one_shot = true
	dog.ignore_time_scale = true
	dog.process_mode = Node.PROCESS_MODE_ALWAYS
	dog.autostart = true
	dog.timeout.connect(func():
		if r.diag != null:
			r.diag.report("ИТОГ")
			print("  Archer.patience_shots=%d free_shots=%d point_blank=%d; Unit.am_archer_stops=%d retargets=%d" % [
				int(Archer.patience_shots), int(Archer.free_shots), int(Archer.point_blank_shots),
				int(Unit.am_archer_stops), int(Unit.am_archer_retargets)])
		print("ЗОНД: %d с прошло, выход" % int(r.sec))
		dog.get_tree().quit())
	get_tree().root.add_child.call_deferred(dog)
	print("ЗОНД: слот %d, %d с" % [slot, int(r.sec)])
