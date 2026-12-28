extends Node
## ЗОНД 21.12.2026: СВИНОВСАДНИКИ ВНУТРИ СТРОЯ ИГРОКА НА СЕЙВАХ ВЛАДЕЛЬЦА.
## Грузит слот, (mode=am) шлёт армию игрока [A] на ближнего врага и раз в
## секунду считает всадников орды «внутри строя» (пехота игрока в 6 м минимум
## в трёх четвертях вокруг) с их способом движения: T — прорыв тарана,
## P — расталкивание, O — приказ хода с правом расталкивать, состояние FSM,
## дистанция до цели. Измеритель, вердиктов нет.
##   <godot> --headless --path . res://qa_m20_01_rider_seep/Save.tscn -- nowait=1 slot=6 [mode=am|none] [sec=40] [knob=…]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
var slot := 6
var sec := 40.0
var mode := "am"
var is_driver := false
var _started := false
var _wall0 := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
		elif s.begins_with("mode="): mode = s.substr(5)
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_m20_01_rider_seep/Save.gd").new()
	drv.set("is_driver", true)
	for k in ["slot", "sec", "mode"]:
		drv.set(k, get(k))
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or _started:
		return
	if Time.get_ticks_msec() - _wall0 > 500000:
		print("  СТОРОЖ: зонд не завершился")
		get_tree().quit(2)
	if GameManager.main == null or not is_instance_valid(GameManager.main) or Unit.game_sec <= 0.0:
		return
	_started = true
	_run()

var _riders: Array = []
var _tr_seen: Dictionary = {}      # всадник → игровая секунда последнего прорыва
var _pl_seen: Dictionary = {}      # всадник → секунда последнего расталкивания
var _tr_path: Dictionary = {}      # всадник → метров пройдено в прорыве
var _tr_last: Dictionary = {}

func _gsec(s: float) -> void:
	var t0: float = Unit.game_sec
	while Unit.game_sec - t0 < s:
		await get_tree().physics_frame
		for u in _riders:
			if u == null or not is_instance_valid(u):
				continue
			var r := u as Unit
			if r.is_dead():
				continue
			if r.in_breakthrough():
				_tr_seen[r] = Unit.game_sec
				var p: Vector3 = r.global_position
				if _tr_last.has(r):
					_tr_path[r] = float(_tr_path.get(r, 0.0)) + (p - (_tr_last[r] as Vector3)).length()
				_tr_last[r] = p
			else:
				_tr_last.erase(r)
			if r._plowing:
				_pl_seen[r] = Unit.game_sec

func _mode_of(r: Unit) -> String:
	var m: String = str(r.state)
	if r.in_breakthrough(): m += "T"
	if r._plowing: m += "P"
	if r.plow_order: m += "O"
	if r.is_charging: m += "C"
	return m

func _run() -> void:
	await _gsec(3.0)
	var sm = GameManager.main.selection_manager
	var men: Array = []
	var c := Vector3.ZERO
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un.faction != Constants.FACTION_PLAYER or un.is_dead() or un.garrisoned or un is Worker or un.squad_id <= 0:
			continue
		men.append(un)
		c += un.global_position
	c /= float(maxi(men.size(), 1))
	print("═════ ЗОНД всадники в строю: слот %d, приказ %s, армия игрока %d" % [slot, mode, men.size()])
	if mode == "am":
		var best := INF
		var foe: Unit = null
		for u in GameManager._live_units:
			if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var un2 := u as Unit
			if un2.faction != Constants.FACTION_GOBLIN or un2.stat_id != "goblin_rider":
				continue
			var d: float = un2.global_position.distance_to(c)
			if d < best:
				best = d
				foe = un2
		if foe != null:
			sm._clear_selection()
			for n in men:
				if is_instance_valid(n) and not (n as Unit).is_dead():
					sm._select(n)
			GameManager.on_selection_changed(sm.selected_units)
			await get_tree().process_frame
			sm.order_at_world(foe.global_position, true)
			print("  [A] по свиновсадникам в %.0f м от центра армии" % best)
	for u0 in GameManager._live_units:
		if u0 != null and is_instance_valid(u0) and (u0 as Unit).faction == Constants.FACTION_GOBLIN and (u0 as Unit).stat_id == "goblin_rider":
			_riders.append(u0)
	var deep_now := 0
	var deep_peak := 0
	var deep_ever: Dictionary = {}
	var deep_prev: Dictionary = {}
	var seep_m := 0.0
	var seep_who: Dictionary = {}
	var after_tr := 0
	var after_pl := 0
	var after_walk := 0
	var tr_path_sum := 0.0
	var nb_kind: Dictionary = {}
	var nb_moving := 0
	var nb_all := 0
	var nb_braced := 0
	var sq_cnt_sum := 0
	var first: Dictionary = {}      # всадник → способ в момент входа в строй
	var prev: Dictionary = {}       # всадник → способ секундой раньше
	var how_in: Dictionary = {}
	var how_before: Dictionary = {}
	var peak := 0
	var trail: Dictionary = {}
	var moved_sum := 0.0
	var walked_in := 0
	var bypass := 0
	var tgt_kind: Dictionary = {}
	var t0: float = Unit.game_sec
	var c0: Array = [Unit.cav_runs, Unit.cav_plows, Unit.cav_gap_stops, Unit.cav_breaks]
	while Unit.game_sec - t0 < sec:
		await _gsec(1.0)
		var riders := 0
		var inside := 0
		deep_now = 0
		var modes: Dictionary = {}
		var far_tgt := 0
		for u in GameManager._live_units:
			if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			var r := u as Unit
			if r.faction != Constants.FACTION_GOBLIN or r.stat_id != "goblin_rider" or r.garrisoned:
				continue
			riders += 1
			var p: Vector3 = r.global_position
			var q: Array = [0, 0, 0, 0]
			for n in GameManager.unit_grid.query_radius(p, 6.0):
				var v := n as Unit
				if v == null or not is_instance_valid(v) or v.is_dead() or v.faction != Constants.FACTION_PLAYER or v is Worker:
					continue
				var dx: float = v.global_position.x - p.x
				var dz: float = v.global_position.z - p.z
				q[(0 if dx >= 0.0 else 1) + (0 if dz >= 0.0 else 2)] += 1
			var full := 0
			for k in q:
				if int(k) >= 3: full += 1
			var md: String = _mode_of(r)
			# Окружён со ВСЕХ четырёх сторон — уже в глубине строя; путь, пройденный
			# в окружении, и есть «ручеёк» (всадник едет внутри чужих порядков)
			if int(q[0]) >= 3 and int(q[1]) >= 3 and int(q[2]) >= 3 and int(q[3]) >= 3:
				deep_now += 1
				deep_ever[r] = true
				if deep_prev.has(r):
					var stp: float = (p - (deep_prev[r] as Vector3)).length()
					if stp > 1.0:
						seep_m += stp
						seep_who[r] = true
				deep_prev[r] = p
			else:
				deep_prev.erase(r)
			# След всадника: где был, далеко ли цель, далеко ли ближний чужой
			var tgd := -1.0
			var tgk := "-"
			var tg0 = r.attack_target
			if tg0 != null and is_instance_valid(tg0):
				tgd = (tg0 as Node3D).global_position.distance_to(p)
				tgk = String((tg0 as Unit).stat_id) if tg0 is Unit else "постройка"
			var nd := INF
			for n3 in GameManager.unit_grid.query_radius(p, 6.0):
				var v3 := n3 as Unit
				if v3 == null or not is_instance_valid(v3) or v3.is_dead() or v3.faction != Constants.FACTION_PLAYER:
					continue
				nd = minf(nd, v3.global_position.distance_to(p))
			if not trail.has(r):
				trail[r] = []
			(trail[r] as Array).append([p, tgd, nd, tgk, md])
			if full >= 3 and not first.has(r):
				if Unit.game_sec - float(_tr_seen.get(r, -99.0)) <= 3.0:
					after_tr += 1
					tr_path_sum += float(_tr_path.get(r, 0.0))
				elif Unit.game_sec - float(_pl_seen.get(r, -99.0)) <= 3.0:
					after_pl += 1
				else:
					after_walk += 1
				var sqs: Dictionary = {}
				for n4 in GameManager.unit_grid.query_radius(p, 3.0):
					var v4 := n4 as Unit
					if v4 == null or not is_instance_valid(v4) or v4.is_dead() or v4.faction != Constants.FACTION_PLAYER:
						continue
					nb_all += 1
					nb_kind[v4.stat_id] = int(nb_kind.get(v4.stat_id, 0)) + 1
					sqs[v4.squad_id] = true
					if v4.state == Unit.State.MOVING: nb_moving += 1
					if v4.repels_charge() and v4.spear_braced(r._facing): nb_braced += 1
				sq_cnt_sum += sqs.size()
				var tr: Array = trail[r]
				var k0: int = maxi(tr.size() - 4, 0)
				var moved: float = ((tr[tr.size() - 1][0] as Vector3) - (tr[k0][0] as Vector3)).length()
				moved_sum += moved
				if moved > 3.0: walked_in += 1
				var past := 0
				for k in range(k0, tr.size() - 1):
					if float(tr[k][1]) > float(tr[k][2]) + 2.0 and float(tr[k][2]) < 2.5:
						past += 1
				if past > 0: bypass += 1
				var tk: String = String(tr[maxi(tr.size() - 2, 0)][3])
				tgt_kind[tk] = int(tgt_kind.get(tk, 0)) + 1
			if full >= 3:
				inside += 1
				modes[md] = int(modes.get(md, 0)) + 1
				var tg = r.attack_target
				if tg != null and is_instance_valid(tg) and (tg as Node3D).global_position.distance_to(p) > r.attack_range + 2.0:
					far_tgt += 1
				if not first.has(r):
					first[r] = md
					how_in[md] = int(how_in.get(md, 0)) + 1
					var pm: String = String(prev.get(r, "?"))
					how_before[pm] = int(how_before.get(pm, 0)) + 1
			prev[r] = md
		peak = maxi(peak, inside)
		deep_peak = maxi(deep_peak, deep_now)
		print("  t=%4.1f всадников %3d, внутри строя %3d (цель дальше оружия у %d); способы %s" % [Unit.game_sec - t0, riders, inside, far_tgt, str(modes)])
	print("ИТОГ: внутри строя побывало %d всадников, пик %d; способ в момент входа %s; секундой раньше %s" % [first.size(), peak, str(how_in), str(how_before)])
	print("      вошедшие: средний путь за 3 с до входа %.1f м, сами проехали > 3 м — %d; шли мимо чужого ближе 2.5 м к цели на 2+ м дальше — %d; цель секундой раньше %s" % [
		moved_sum / float(maxi(first.size(), 1)), walked_in, bypass, str(tgt_kind)])
	print("      В ГЛУБИНЕ (окружён с четырёх сторон): побывало %d, пик %d; ехали в окружении (> 1 м/с) %d всадников, всего %.0f м" % [
		deep_ever.size(), deep_peak, seep_who.size(), seep_m])
	print("      КАНАЛ ВХОДА: после прорыва тарана (≤3 с) %d (средний путь прорыва %.1f м), после расталкивания %d, шагом/в бою %d" % [
		after_tr, tr_path_sum / float(maxi(after_tr, 1)), after_pl, after_walk])
	print("      соседи игрока в 3 м при входе: всего %d, по родам %s; идут %d, упёртых копий %d; разных отрядов вокруг в среднем %.1f" % [
		nb_all, str(nb_kind), nb_moving, nb_braced, float(sq_cnt_sum) / float(maxi(first.size(), 1))])
	print("      за окно: прорывов %d, расталкиваний %d, стопов у щели %d, прорывов к своим %d, боёв в щели (cav_gap_engage) %d" % [
		Unit.cav_runs - int(c0[0]), Unit.cav_plows - int(c0[1]), Unit.cav_gap_stops - int(c0[2]), Unit.cav_breaks - int(c0[3]), Unit.cav_gap_engages])
	var pl := 0
	var gr := 0
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var w := u as Unit
		if w.faction == Constants.FACTION_PLAYER and not (w is Worker) and w.squad_id > 0: pl += 1
		elif w.faction == Constants.FACTION_GOBLIN and w.stat_id == "goblin_rider": gr += 1
	print("      в конце: бойцов игрока %d, свиновсадников %d" % [pl, gr])
	print("═════ КОНЕЦ ═════")
	get_tree().quit()
