extends Node
## ЗОНД (вердиктов нет): «ОТБЕГАЮТ, РАЗВОРАЧИВАЮТСЯ И СНОВА БЕГУТ» на сейве.
## Грузит слот (0 — автосейв), sec секунд следит за рукопашными бойцами отрядов
## игрока. Путь бойца режется на «плечи»: плечо ≥ LEG м, затем ход в обратную
## сторону (cos < −0.5) ещё на ≥ LEG м = РАЗВОРОТ. Печатает развороты по родам
## и рядам, бойцов с ≥ 2 разворотами (петля), чей приказ начал обратное плечо
## (Unit.dbg_src) и какой приказ был до него.
##   <godot> --headless --path . res://qa_m19_probe/Zigzag.tscn -- nowait=1 slot=0 [sec=60] [knob=…]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const LEG := 1.5
var slot := 0
var sec := 60.0
var is_driver := false
var _started := false
var _wall0 := 0

func _ready() -> void:
	Unit.dbg_order_src = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	_Save.AUTOSAVE_PATH = "user://autosave.tts"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_m19_probe/Zigzag.gd").new()
	drv.set("is_driver", true)
	drv.set("slot", slot)
	drv.set("sec", sec)
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or _started:
		return
	if Time.get_ticks_msec() - _wall0 > 560000:
		print("  СТОРОЖ: зонд не завершился")
		get_tree().quit(2)
	if GameManager.main == null or not is_instance_valid(GameManager.main) or Unit.game_sec <= 0.0:
		return
	_started = true
	_run()

func _run() -> void:
	var asv = GameManager.main.get("autosave")
	if asv != null:
		(asv as Node).set_process(false)
		(asv as Node).set_physics_process(false)
	for _i in range(30):
		await get_tree().physics_frame
	# id → [начало плеча, направление плеча (Vector2), длина плеча, точка разворота-кандидата, разворотов, прошл. позиция, приказ плеча]
	GameManager.ease_dbg_on = true
	var st: Dictionary = {}
	var by_src: Dictionary = {}
	var by_pair: Dictionary = {}
	var by_kind: Dictionary = {}
	var by_foe: Dictionary = {}
	var t0: float = Unit.game_sec
	var n_units := 0
	while Unit.game_sec - t0 < sec:
		for _i in range(15):
			await get_tree().physics_frame
		for x in GameManager._live_units:
			if x == null or not is_instance_valid(x):
				continue
			var u := x as Unit
			if u.faction != Constants.FACTION_PLAYER or u.is_dead() or u.garrisoned or u.squad_id <= 0 or u is Worker or u.ranged_kind():
				continue
			var id: int = u.get_instance_id()
			var p := Vector2(u.position.x, u.position.z)
			var r: Variant = st.get(id)
			if r == null:
				st[id] = [p, Vector2.ZERO, 0.0, p, 0, p, u.dbg_src, u.stat_id, [], u.squad_id]
				continue
			var ra: Array = r
			var a0: Vector2 = ra[0]
			var far: Vector2 = ra[3]         # самая дальняя точка плеча
			var leg: Vector2 = far - a0
			var ll: float = leg.length()
			var cur: Vector2 = p - a0
			if ll < LEG:
				# плечо ещё не набрано: тянем дальнюю точку
				if cur.length() > ll:
					ra[3] = p
					ra[6] = u.dbg_src
				continue
			var along: float = cur.dot(leg / ll)
			if along > ll:
				ra[3] = p
			elif ll - along >= LEG:
				# ушёл назад от дальней точки на LEG — разворот
				ra[4] = int(ra[4]) + 1
				var src: String = u.dbg_src.get_slice("<", 0) + "<" + u.dbg_src.get_slice("<", 1)
				var prev: String = String(ra[6]).get_slice("<", 0) + "<" + String(ra[6]).get_slice("<", 1)
				by_src[src] = int(by_src.get(src, 0)) + 1
				var pk: String = prev + "  →  " + src
				by_pair[pk] = int(by_pair.get(pk, 0)) + 1
				var kk: String = "%s ряд%d" % [u.stat_id, mini(u._live_rank, 3)]
				by_kind[kk] = int(by_kind.get(kk, 0)) + 1
				if src.begins_with("move:"):
					var eo: Vector3 = GameManager.unit_grid.nearest_enemy_offset(u, 25.0)
					var el: float = eo.length()
					var ek: String = "врага в 25 м нет" if el < 0.001 else ("враг ближе 7 м" if el < 7.0 else ("враг в 7-15 м" if el < 15.0 else "враг в 15-25 м"))
					ek += "; отряд в бою=" + str(GameManager.squad_in_combat(u.squad_id)) + "; [A]=" + str(GameManager.am_marching.has(u.squad_id))
					by_foe[ek] = int(by_foe.get(ek, 0)) + 1
				var eo2: Vector3 = GameManager.unit_grid.nearest_enemy_offset(u, 25.0)
				var tg: String = "нет"
				if u.attack_target != null and is_instance_valid(u.attack_target):
					tg = "%s в %.0f м" % [(u.attack_target as Unit).stat_id if u.attack_target is Unit else "постройка", u.global_position.distance_to(u.attack_target.global_position)]
				(ra[8] as Array).append("t=%.1f плечо %.1f м [%s] → [%s]; враг %s; цель %s; сост %d; замок %s; приказ игрока %s; в бою %s; до поста %.1f" % [
					Unit.game_sec - t0, ll, prev, src, ("%.0f м" % eo2.length()) if eo2.length() > 0.001 else ">25 м", tg, int(u.state), str(u.target_lock),
					str(u.player_order_active()), str(GameManager.squad_in_combat(u.squad_id)), Vector2(u.post_pos.x - u.position.x, u.post_pos.z - u.position.z).length()])
				ra[0] = far
				ra[3] = p
				ra[6] = u.dbg_src
		n_units = st.size()
	var tot := 0
	var loopers := 0
	var worst := 0
	for id in st:
		var c: int = int((st[id] as Array)[4])
		tot += c
		worst = maxi(worst, c)
		if c >= 2:
			loopers += 1
	print("  слот %d, %.0f с: рукопашных бойцов игрока %d" % [slot, sec, n_units])
	print("  РАЗВОРОТОВ: %d" % tot)
	print("  ПЕТЛЯ: бойцов с ≥ 2 разворотами %d, худший боец %d; сторож: ждало %d, отложенных отказов %d, без возврата на пост %d" % [loopers, worst, GameManager.reform_foe_holds, GameManager.reform_auto_skips, GameManager.reform_post_denied])
	var sqc := {}
	for id in st:
		var c2: int = int((st[id] as Array)[4])
		if c2 >= 2:
			var sd: int = int((st[id] as Array)[9])
			sqc[sd] = int(sqc.get(sd, 0)) + 1
	var sk: Array = sqc.keys()
	sk.sort_custom(func(x, y): return int(sqc[x]) > int(sqc[y]))
	for sd in sk.slice(0, 5):
		var sqd: Dictionary = GameManager.squads.get(sd, {})
		print("  отряд %d (%s, стойка %s, [A]=%s, фокус на %d): петлевиков %d" % [sd, sqd.get("type", "?"), str(sqd.get("stance", "?")),
			str(GameManager.am_marching.has(sd)), GameManager.focus.of(sd), sqc[sd]])
		var shown := 0
		for id in st:
			var ra2: Array = st[id]
			if int(ra2[9]) == sd and int(ra2[4]) >= 2 and shown < 2:
				shown += 1
				for ln in (ra2[8] as Array):
					print("      ", ln)
				print("      --")
	var eh := {}
	for e in GameManager.ease_dbg:
		var d1: float = float(e[4])
		var d2: float = float(e[5])
		var k: String = "%s → %s (сторона %d): до бойца %s, до центра его отряда %s, бежит=%s, отряд из %s" % [e[1], e[2], e[3],
			"<8" if d1 < 8.0 else ("8-15" if d1 < 15.0 else ">15"), "<12" if d2 < 12.0 else ("12-25" if d2 < 25.0 else ">25"), e[6],
			"1" if int(e[8]) <= 1 else ("2-9" if int(e[8]) < 10 else "10+")]
		eh[k] = int(eh.get(k, 0)) + 1
	print("  «вольно — в бой отрядом»: вызовов %d" % GameManager.ease_dbg.size())
	var ek: Array = eh.keys()
	ek.sort_custom(func(x, y): return int(eh[x]) > int(eh[y]))
	for k in ek.slice(0, 14):
		print("    %4d  %s" % [eh[k], k])
	var per := {}
	for e in GameManager.ease_dbg:
		per[int(e[0])] = int(per.get(int(e[0]), 0)) + 1
	var pv: Array = per.values()
	pv.sort()
	pv.reverse()
	print("    по отрядам (вызовов на отряд): %s" % str(pv.slice(0, 20)))
	for pr in [["по родам и рядам:", by_kind], ["приказ, начавший обратное плечо:", by_src], ["обратное плечо начато ходом — где враг:", by_foe], ["пара приказов (плечо → обратное):", by_pair]]:
		var dct: Dictionary = pr[1]
		var nk: Array = dct.keys()
		nk.sort_custom(func(a, b): return int(dct[a]) > int(dct[b]))
		print("  ", pr[0])
		for k in nk.slice(0, 12):
			print("    %4d  %s" % [int(dct[k]), String(k)])
	get_tree().quit()
