extends Node
## ЗОНД 21.12.2026 (вердиктов нет): РЫВОК bld_base — ЦЕНА ВЫХОДА ЗАКАЗА ИЗ ЗДАНИЯ.
## Грузит сейв, у каждой постройки игрока с наймом завершает заказ отряда и
## меряет кадр здания (_process) и по отдельности: полосу выхода, место у
## флажка, блок у флажка. rally=army — флажок в центр армии (занятое место).
##   godot --headless --path . res://qa_m20_upg/Bld.tscn -- nowait=1 slot=7 [rally=army] [knob=…]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
var slot := 7
var rally := ""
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
		elif s.begins_with("rally="): rally = s.substr(6)
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_m20_upg/Bld.gd").new()
	drv.set("is_driver", true)
	drv.set("slot", slot)
	drv.set("rally", rally)
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or _started:
		return
	if Time.get_ticks_msec() - _wall0 > 250000:
		print("  СТОРОЖ: зонд не завершился")
		get_tree().quit(2)
	if GameManager.main == null or not is_instance_valid(GameManager.main) or Unit.game_sec <= 0.0:
		return
	_started = true
	_run()

func _ms(t0: int) -> float:
	return float(Time.get_ticks_usec() - t0) * 0.001

func _run() -> void:
	for i in range(240):
		await get_tree().physics_frame
	ResourceManager.call("add_resources", Constants.FACTION_PLAYER, {"gold": 500000, "wood": 500000, "stone": 500000, "food": 500000}) if ResourceManager.has_method("add_resources") else null
	var cx := 0.0
	var cz := 0.0
	var n := 0
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u) and (u as Unit).faction == Constants.FACTION_PLAYER and (u as Unit).squad_id > 0 and not (u as Unit).garrisoned:
			cx += (u as Unit).position.x; cz += (u as Unit).position.z; n += 1
	var army_c := Vector3(cx / float(maxi(n, 1)), 0.0, cz / float(maxi(n, 1)))
	print("═════ ЗОНД bld_base: слот %d, отрядов на карте %d, флажок: %s; spot_free_ring=%s rally_block=%s spot_cheap=%s" % [
		slot, GameManager.squads.size(), ("центр армии" if rally == "army" else "как в сейве"),
		str(_Opt.spot_free_ring), str(_Opt.rally_block), str(_Opt.spot_cheap)])
	var worst := 0.0
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		var bl := b as Building
		if bl == null or not bl.has_method("queue_unit") or bl.get("production_queue") == null:
			continue
		if rally == "army":
			bl.has_rally = true
			bl.rally_point = army_c
		if not bl.has_rally:
			continue
		var kind := "spearman"
		var sz: int = bl.squad_size
		var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, kind)
		var want_r: float = sqrt(float(maxi(sz, 1))) * 0.5 * GameManager.SQUAD_SPOT_SPACING + 0.4
		var t0: int = Time.get_ticks_usec()
		var lane: int = bl._free_exit_lane(sid, sz, bl.square_cols(sz, bl.squad_cols), bl.spawn_spacing(bl.squad_spacing))
		var t_lane: float = _ms(t0)
		t0 = Time.get_ticks_usec()
		var sp: Vector3 = GameManager.free_squad_spot(sid, bl.rally_point, {}, want_r)
		var t_spot: float = _ms(t0)
		t0 = Time.get_ticks_usec()
		var sp2: Vector3 = bl._rally_block_spot(sid, bl.rally_point, want_r, sp)
		var t_blk: float = _ms(t0)
		bl._lane_owner.erase(lane)
		bl._rally_cells.clear()
		GameManager.squads.erase(sid)
		worst = maxf(worst, t_lane + t_spot + t_blk)
		print("  %s: размер отряда %d | полоса выхода %.2f мс, место у флажка %.2f мс (сдвиг %.1f м), блок у флажка %.2f мс (сдвиг %.1f м) | всего %.1f мс" % [
			String(bl.get_script().resource_path.get_file()), sz, t_lane, t_spot,
			Vector2(sp.x - bl.rally_point.x, sp.z - bl.rally_point.z).length(), t_blk,
			Vector2(sp2.x - bl.rally_point.x, sp2.z - bl.rally_point.z).length(), t_lane + t_spot + t_blk])
	print("  ХУДШЕЕ: %.1f мс" % worst)
	# ── Настоящий заказ: по отряду в каждом здании найма, кадры до выхода всех ──
	_Opt.sys_meter = true
	var ordered := 0
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		var bl := b as Building
		if bl == null:
			continue
		var f: String = String(bl.get_script().resource_path.get_file())
		var kind := ""
		if f == "Barracks.gd": kind = "spearman"
		elif f == "Archery.gd": kind = "archer"
		elif f == "Castle.gd": kind = "warrior"
		if kind == "":
			continue
		# Мимо ворот найма (лимит отрядов сейва полон): запись очереди — как в queue_unit
		bl.production_queue.append({"name": kind, "time": 0.05, "size": clampi(bl.squad_size, 1, bl.MAX_SQUAD_SIZE),
			"cols": bl.squad_cols, "spacing": bl.squad_spacing, "cost": {}})
		bl.set_process(true)
		ordered += 1
	print("  ЗАКАЗ: по отряду в %d зданиях" % ordered)
	# Потрёпанные отряды — в крепость (как «В замок» / очередь лечения)
	var sent := 0
	for sid in GameManager.squads.keys():
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq.get("faction", -1)) != Constants.FACTION_PLAYER or (sq.get("members", []) as Array).size() < 5:
			continue
		if sent < 12 and GameManager.squad_to_castle(int(sid)):
			sent += 1
	print("  В ЗАМОК: отправлено отрядов %d" % sent)
	var top: Dictionary = {}
	var worst_f := 0.0
	var worst_s := ""
	for i in range(300):
		_Opt.sys_reset()
		var u0: int = GameManager._live_units.size()
		await get_tree().process_frame
		var base := 0.0
		var parts := ""
		for r in _Opt.sys_report():
			var nm: String = String(r[0])
			if nm == "bld_base":
				base = float(r[1]) * 0.001
			if nm.begins_with("bld:"):
				parts += "%s %.1f; " % [nm, float(r[1]) * 0.001]
				top[nm] = maxf(float(top.get(nm, 0.0)), float(r[1]) * 0.001)
		if base > worst_f:
			worst_f = base
			worst_s = "кадр %d: bld_base %.1f мс (%s), бойцов родилось %d" % [i, base, parts, GameManager._live_units.size() - u0]
	print("  ХУДШИЙ КАДР ЗДАНИЙ: ", worst_s)
	print("  ПИК ПО ЧАСТЯМ ЗА 300 КАДРОВ, мс: ", top)
	# ── Ступени обороны: крепость и бараки по одной, кадр завершения ──
	for b in get_tree().get_nodes_in_group(Constants.building_group(Constants.FACTION_PLAYER)):
		var bl := b as Building
		if bl == null or not bl.has_method("def_start"):
			continue
		var f: String = String(bl.get_script().resource_path.get_file())
		if f != "Castle.gd" and f != "Barracks.gd":
			continue
		for stage in range(3):
			if not bl.def_start():
				break
			for i in range(5):
				await get_tree().process_frame
			bl.set("_def_left", 0.02)
			var wf := 0.0
			var ws := ""
			var u1: int = GameManager._live_units.size()
			for i in range(30):
				_Opt.sys_reset()
				await get_tree().process_frame
				for r in _Opt.sys_report():
					if String(r[0]) == "bld:улучшение в очереди" and float(r[1]) * 0.001 > wf:
						wf = float(r[1]) * 0.001
			print("  СТУПЕНЬ ОБОРОНЫ %s №%d: кадр завершения %.1f мс, бойцов прибавилось %d" % [f, stage + 1, wf, GameManager._live_units.size() - u1])
	print("═════ КОНЕЦ ═════")
	get_tree().quit(0)
