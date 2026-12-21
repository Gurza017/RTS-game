extends Node
## ЗОНД (вердиктов нет): ПЕТЛЯ «ОТБЕЖАЛ — ВЕРНУЛСЯ» НА СЕЙВЕ ВЛАДЕЛЬЦА.
## Грузит слот (0 — автосейв), sec секунд следит за бойцами отрядов игрока:
## место, где боец последний раз бил в досягаемости (якорь) → ушёл от него на
## ≥ OUT м, не достаёт цель → снова бьёт в ≤ BACK м от якоря = один цикл.
## Печатает циклы по родам/рядам, источник последнего приказа уходящих
## (Unit.dbg_src), состояние в миг ухода.
##   <godot> --headless --path . res://qa_m19_probe/SaveLoop.tscn -- nowait=1 slot=0 [sec=60] [knob=…]
const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const OUT := 1.5
const BACK := 1.0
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
	var drv: Node = load("res://qa_m19_probe/SaveLoop.gd").new()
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
	# Автосейв зонда не должен затереть автосейв владельца
	var asv = GameManager.main.get("autosave")
	if asv != null:
		asv.set_process(false)
		asv.set_physics_process(false)
	for _i in range(30):
		await get_tree().physics_frame
	var st: Dictionary = {}     # id → [якорь, фаза, циклы, род, t ухода]
	var notes: Dictionary = {}
	var srcs: Dictionary = {}
	var back: Dictionary = {}
	var t0: float = Unit.game_sec
	var seen := 0
	var fighting_max := 0
	while Unit.game_sec - t0 < sec:
		for _i in range(6):
			await get_tree().physics_frame
		var fighting := 0
		for x in GameManager._live_units:
			if x == null or not is_instance_valid(x):
				continue
			var u := x as Unit
			if u.faction != Constants.FACTION_PLAYER or u.is_dead() or u.garrisoned or u.squad_id <= 0 or u is Worker or u.ranged_kind():
				continue
			var id: int = u.get_instance_id()
			var hit: bool = u.state == Unit.State.ATTACKING and u.target_in_range()
			if hit:
				fighting += 1
			var r: Variant = st.get(id)
			if r == null:
				if hit:
					st[id] = [u.position, 0, 0, u.stat_id, 0.0]
				continue
			var ra: Array = r
			var d: float = Vector2(u.position.x - (ra[0] as Vector3).x, u.position.z - (ra[0] as Vector3).z).length()
			if int(ra[1]) == 0:
				if hit:
					ra[0] = u.position
				elif d >= OUT:
					ra[1] = 1
					ra[4] = Unit.game_sec
					var key: String = "%s ряд%d сост=%d цель=%s замок=%s" % [u.stat_id, mini(u._live_rank, 3), int(u.state),
						("нет" if u.attack_target == null or not is_instance_valid(u.attack_target) else ("здание" if u.attack_target is Building else "боец")), str(u.target_lock)]
					notes[key] = int(notes.get(key, 0)) + 1
					srcs[u.dbg_src] = int(srcs.get(u.dbg_src, 0)) + 1
					ra.append(u.dbg_src)
			else:
				if hit:
					ra[1] = 0
					ra[2] = int(ra[2]) + 1
					ra[0] = u.position
					var sk: String = String(ra.pop_back())
					back[sk] = int(back.get(sk, 0)) + 1
				elif Unit.game_sec - float(ra[4]) > 10.0:
					ra[1] = 0
					ra[0] = u.position
					ra.pop_back()
		fighting_max = maxi(fighting_max, fighting)
		seen = st.size()
	var tot := 0
	var loopers := 0
	var by: Dictionary = {}
	for id in st:
		var ra: Array = st[id]
		tot += int(ra[2])
		if int(ra[2]) >= 2:
			loopers += 1
		if int(ra[2]) > 0:
			by[ra[3]] = int(by.get(ra[3], 0)) + int(ra[2])
	print("  слот %d, %.0f с: бивших бойцов игрока %d (одновременно до %d)" % [slot, sec, seen, fighting_max])
	print("  ЦИКЛОВ «бил — ушёл ≥ %.1f м — снова бьёт за 10 с» (рукопашные): %d (%.2f на бойца в минуту); бойцов с ≥ 2 циклами: %d; по родам: %s" % [
		OUT, tot, float(tot) / float(maxi(seen, 1)) / sec * 60.0, loopers, str(by)])
	for title in ["в миг ухода:", "последний приказ ушедшего:", "из них снова бьют за 10 с (ЦИКЛ):"]:
		var dct: Dictionary = notes if title.begins_with("в миг") else (srcs if title.begins_with("посл") else back)
		var nk: Array = dct.keys()
		nk.sort_custom(func(a, b): return int(dct[a]) > int(dct[b]))
		print("  ", title)
		for k in nk.slice(0, 12):
			print("    %4d  %s" % [int(dct[k]), String(k)])
	get_tree().quit()
