extends Node

## ЧИСТЫЙ A/B ПО ТЕЛАМ БЕЗ ПОТОЛКА КАДРОВ (ТЗ 16.11.2026, третье письмо).
## Сейв владельца (полная армия) + тела: 0 / ~1800 / 5000 на ОДНОЙ сцене,
## V-Sync выключен, Engine.max_fps = 0. Тела берутся настоящие: треть отрядов
## гибнет, слепок тел снимается, сейв грузится ЗАНОВО (армия снова целая) и
## тела кладутся поверх; 5000 — тот же слепок, размноженный со сдвигом.
## Фазы чередуются раундами (порядок переворачивается), ИИ сторон заморожен.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_load_good/CorpseAB.tscn -- bg=1 [file=<.tts>] [sec=5] [rounds=2]

const _Save := preload("res://scripts/SaveLoadManager.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")

var _file := "user://save_1.tts"
var _sec := 5.0
var _rounds := 2
var main = null

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.get_32(); f.get_32(); f.get_32()
	var d: Variant = f.get_var(false)
	f.close()
	return d as Dictionary if typeof(d) == TYPE_DICTIONARY else {}

func _boot(st: Dictionary) -> void:
	if main != null and is_instance_valid(main):
		main.get_parent().remove_child(main)
		main.queue_free()
		await frames(3)
	var meta: Dictionary = st.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	GameManager.pending_load = st.duplicate(true)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(20)
	await pframes(30)

## Слепок тел, размноженный до target штук (копии сдвинуты на несколько метров)
func _scaled(src: Dictionary, target: int) -> Dictionary:
	var n0: int = int(src["n"])
	var out: Dictionary = src.duplicate(true)
	var b: PackedInt32Array = src["b"]
	var pos: PackedFloat32Array = src["pos"]
	var lay: PackedFloat32Array = src["lay"]
	var meta: PackedInt32Array = src["meta"]
	var ob := PackedInt32Array(); var op := PackedFloat32Array()
	var ol := PackedFloat32Array(); var om := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for k in range(target):
		var i: int = k % n0
		var lap: int = k / n0
		ob.append(b[i])
		var dx: float = 0.0 if lap == 0 else rng.randf_range(-7.0, 7.0)
		var dz: float = 0.0 if lap == 0 else rng.randf_range(-7.0, 7.0)
		var x: float = pos[i * 3] + dx
		var z: float = pos[i * 3 + 2] + dz
		op.append(x); op.append(pos[i * 3 + 1] if lap == 0 else GameManager.get_terrain_height(x, z) + lay[i * 6 + 5]); op.append(z)
		for j in range(6):
			ol.append(lay[i * 6 + j])
		for j2 in range(4):
			om.append(meta[i * 4 + j2])
	out["n"] = target
	out["b"] = ob; out["pos"] = op; out["lay"] = ol; out["meta"] = om
	return out

func _set_bodies(src: Variant) -> int:
	GameManager.corpses.wipe()
	if src == null:
		return 0
	return GameManager.corpses.restore(src, main.world_root())

## Замер: времена кадров по стене. [ср. мс, медиана мс, p99 мс, FPS ср., FPS 1 % худших, вызовов отрисовки]
func _measure() -> Array:
	await frames(60)
	var ts := PackedFloat32Array()
	var t0: int = Time.get_ticks_usec()
	var prev: int = t0
	var dc := 0.0
	var dn := 0
	while float(Time.get_ticks_usec() - t0) / 1e6 < _sec:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		ts.append(float(now - prev) / 1000.0)
		prev = now
		dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		dn += 1
	var arr: Array = Array(ts)
	arr.sort()
	var sum := 0.0
	for v in arr:
		sum += float(v)
	var avg: float = sum / float(arr.size())
	var med: float = float(arr[arr.size() / 2])
	var p99: float = float(arr[mini(arr.size() - 1, int(float(arr.size()) * 0.99))])
	return [avg, med, p99, 1000.0 / avg, 1000.0 / p99, dc / float(maxi(dn, 1))]

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("file="):
			_file = s.substr(5)
		elif s.begins_with("sec="):
			_sec = float(s.substr(4))
		elif s.begins_with("rounds="):
			_rounds = int(s.substr(7))
	var dog := Timer.new()
	dog.wait_time = 900.0
	dog.one_shot = true
	dog.timeout.connect(func(): print("СТОРОЖ: таймаут"); get_tree().quit(1))
	add_child(dog)
	dog.start()
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	get_tree().root.content_scale_size = Vector2i(1920, 1080)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	await get_tree().process_frame
	var st: Dictionary = _read(_file)
	if st.is_empty():
		print("НЕ ПРОШЛО: файл не читается ", _file)
		get_tree().quit(1)
		return
	# ── 1. Настоящие тела: треть отрядов гибнет, слепок тел — в сторону ────
	await _boot(st)
	for un in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(un) and un is Unit and (un as Unit).squad_id % 3 == 0 and not (un is Worker) and not (un as Unit).is_dead():
			(un as Unit).take_damage((un as Unit).max_health * 100.0, null)
	await pframes(120)
	var caps: Dictionary = GameManager.corpses.capture()
	var n_real: int = int(caps["n"])
	# ── 2. Сейв заново (армия целая), ИИ заморожен, туман как в игре ───────
	await _boot(st)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for nm in ["enemy_ai", "goblin_ai", "gnoll_ai", "cav_commander", "lair_director", "pig_boss_cmd", "assault_event", "autosave"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd):
			(nd as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var big: Dictionary = _scaled(caps, 5000)
	var sets: Array = [["без тел", null], ["тел %d" % n_real, caps], ["тел 5000", big]]
	var cam := main.get("_camera") as RTSCamera
	cam.max_height = 400.0
	# Центр тел
	var cx := 0.0; var cz := 0.0
	var pp: PackedFloat32Array = caps["pos"]
	for i in range(n_real):
		cx += pp[i * 3]; cz += pp[i * 3 + 2]
	var centre := Vector3(cx / float(maxi(n_real, 1)), 0.0, cz / float(maxi(n_real, 1)))
	print("V-Sync %d, max_fps %d, бойцов %d, тел в слепке %d, центр тел %s" % [
		DisplayServer.window_get_vsync_mode(), Engine.max_fps,
		get_tree().get_nodes_in_group("all_units").size(), n_real, str(centre)])
	await frames(600)      # приказы из сейва улеглись
	var views: Array = [["поле боя, общий план (высота 160)", centre, 160.0],
		["поле боя, игровой зум (высота 60)", centre, 60.0],
		["тела за кадром (угол карты)", Vector3(-190.0, 0.0, 120.0), 60.0]]
	for vw in views:
		cam.jump_to(vw[1], float(vw[2]))
		await frames(30)
		print("\n═════ ВИД: %s ═════" % String(vw[0]))
		var acc: Array = [[], [], []]
		for r in range(_rounds):
			var order: Array = [0, 1, 2] if r % 2 == 0 else [2, 1, 0]
			for k in order:
				var laid: int = _set_bodies(sets[k][1])
				var m: Array = await _measure()
				(acc[k] as Array).append(m)
				print("  раунд %d  %-10s (легло %4d): %.2f мс/кадр (медиана %.2f, p99 %.2f) = %.0f к/с, 1%% худших %.0f к/с, вызовов %.0f" % [
					r + 1, String(sets[k][0]), laid, m[0], m[1], m[2], m[3], m[4], m[5]])
		var base := 0.0
		for k2 in range(3):
			var a_ms := 0.0; var a_med := 0.0; var a_p99 := 0.0; var a_dc := 0.0
			for m2 in (acc[k2] as Array):
				a_ms += float(m2[0]); a_med += float(m2[1]); a_p99 += float(m2[2]); a_dc += float(m2[5])
			var cnt: float = float((acc[k2] as Array).size())
			a_ms /= cnt; a_med /= cnt; a_p99 /= cnt; a_dc /= cnt
			if k2 == 0:
				base = a_med
			print("  ИТОГ %-10s: %.2f мс/кадр, медиана %.2f мс (%.0f к/с), p99 %.2f мс (%.0f к/с), вызовов %.0f | цена тел %+.2f мс по медиане" % [
				String(sets[k2][0]), a_ms, a_med, 1000.0 / a_med, a_p99, 1000.0 / a_p99, a_dc, a_med - base])
	print("=== qa_load_good/CorpseAB: готово ===")
	get_tree().quit(0)
