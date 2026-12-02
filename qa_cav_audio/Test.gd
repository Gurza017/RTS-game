extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_CAV_AUDIO — ТЗ 13.11.2026, озвучка лошадей и кавалерии. Headless.
## ═══════════════════════════════════════════════════════════════════════════
## A — ассеты: нарезка на месте, имена совпадают с диском до регистра (PCK
##     регистрозависим), лупы в all_asset_paths, WAV зациклен по всей длине
## B — марширующий отряд конницы звучит галопом-табуном, а не маршем пехоты;
##     кабаны орды — тоже; режимы ручки cav_gallop_audio 2/1/0
## C — остатки (≤ 3 живых) и отходящий отряд — одиночный галоп
## D — разгон: табун громче и чаще, на начале рывка открыто окно клича
## E — клич «Charge!»: приказ атаки открывает окно, повтор в окне глушится,
##     у кабанов клича нет, ручка cav_charge_cry выключает; крючок в
##     SelectionManager на месте
## F — столкновение: удар копыт и клич (cav_clash), живой контакт всадников
##     с мечниками открывает окно удара копыт
## G — громкости (PCM через AudioEffectCapture: dummy-драйвер микширует):
##     табун тише бега пехоты, но слышен; одиночка тише табуна; слои дают тот
##     же уровень, что цельный луп; клич и удар копыт тише sword_hit
## Ручки: only=abcdefg

const _Opt := preload("res://scripts/perf_config.gd")
const F := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY
const GOB := Constants.FACTION_GOBLIN

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _only := "abcdefg"
var _done := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	get_tree().create_timer(400.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_cav_audio: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _unit(uid: String, f: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = f
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(uid: String, f: int, at: Vector3, n: int, cols: int = 6) -> int:
	var sid: int = GameManager.new_squad(f, uid)
	for i in range(n):
		var p: Vector3 = at + Vector3((float(i % cols) - float(cols - 1) * 0.5) * 1.2, 0.0, float(i / cols) * 1.2)
		GameManager.add_to_squad(sid, _unit(uid, f, p))
	return sid

func _members(sid: int) -> Array:
	var o: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return o
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			o.append(m)
	return o

func _kill(sids: Array) -> void:
	for s in sids:
		for u in _members(int(s)):
			(u as Unit).take_damage(1.0e12)

func _wipe(at: Vector3, r: float) -> void:
	main._clear_area_of_resources(at, r)
	main._clear_trees(at, r)
	for u in GameManager._live_units.duplicate():
		if is_instance_valid(u) and not (u as Unit).is_dead() \
				and (u as Node3D).global_position.distance_to(at) < r:
			(u as Unit).take_damage(1.0e12)

## Площадка: квадрат ±12 м проходим и сух, в поле карты
func _free_spot(base: Vector3) -> Vector3:
	for ring in range(0, 8):
		for ix in range(-ring, ring + 1):
			for iz in range(-ring, ring + 1):
				if maxi(absi(ix), absi(iz)) != ring:
					continue
				var c := base + Vector3(float(ix) * 10.0, 0.0, float(iz) * 10.0)
				var ok: bool = absf(c.x) < main.MAP_HALF_X - 40.0 and absf(c.z) < main.MAP_HALF_Z - 40.0
				for gx in range(-8, 9):
					for gz in range(-8, 9):
						var x: float = c.x + float(gx) * 2.0
						var z: float = c.z + float(gz) * 2.0
						if not GameManager.is_passable(x, z) or GameManager.is_water(x, z):
							ok = false
							break
					if not ok:
						break
				if ok:
					return c
	return base

func _win(key: int, slot: int) -> bool:
	return AudioManager._squad_voice_last.has(key * AudioManager.VOICE_SLOTS + slot if slot != 0 else key)

func _move(sid: int, to: Vector3, keep_retreat: bool = false) -> void:
	for u in _members(sid):
		(u as Unit).command_move(to + ((u as Unit).global_position - _centre(sid)), false,
			Vector3.ZERO, keep_retreat, true)

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0.0, c.y) if c.is_finite() else Vector3.ZERO

func _look(at: Vector3) -> void:
	if main._camera != null:
		main._camera.jump_to(at)

## Ждём, пока род зазвучит у нужного отряда (свойство, потолок в физкадрах)
func _wait_voice(kind: int, sid: int, cap: int = 240) -> int:
	var t := 0
	while t < cap:
		var rec: Dictionary = AudioManager.gallop_voice(kind)
		if not rec.is_empty() and int(rec["sid"]) == sid:
			return t
		await pframes(1)
		t += 1
	return -1

func _run() -> void:
	seed(1113)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	_Opt.squad_probes = false
	_Opt.truce_strict = false
	print("  режим галопа %d, клич %s, зум %.2f" % [_Opt.cav_gallop_audio, str(_Opt.cav_charge_cry),
		GameManager.view_zoom()])
	if "a" in _only: _a_assets()
	if "b" in _only: await _b_herd()
	if "c" in _only: await _c_lone()
	if "d" in _only: await _d_charge()
	if "e" in _only: await _e_cry()
	if "f" in _only: await _f_clash()
	if "g" in _only: await _g_levels()
	_finish()

# ─────────────────────────────────────────────────────────────────────────────
func _a_assets() -> void:
	print("\n═════ A. АССЕТЫ ═════")
	var files: Array = []
	for c in ["cav_charge_cry", "cav_gallop_burst"]:
		for f in (AudioManager.SFX_BANK[c] as Array):
			files.append(AudioManager.sfx_path(String(f)))
	files.append(AudioManager.GALLOP_HERD_LOOP)
	files.append(AudioManager.GALLOP_LONE_LOOP)
	# Регистр — по списку каталога (стенд, не игра: в игре перебора каталогов нет)
	var on_disk: PackedStringArray = DirAccess.get_files_at(AudioManager.DIR_SFX)
	var bad: Array = []
	for p in files:
		if not ResourceLoader.exists(String(p)) or not (String(p).get_file() in on_disk):
			bad.append(String(p).get_file())
	verdict("A1 нарезка на месте: клич ×3, удар копыт ×3, два лупа; имена до регистра",
		bad.is_empty() and (AudioManager.SFX_BANK["cav_charge_cry"] as Array).size() == 3
		and (AudioManager.SFX_BANK["cav_gallop_burst"] as Array).size() == 3, "плохие %s" % str(bad))
	var paths: PackedStringArray = AudioManager.all_asset_paths()
	verdict("A2 лупы галопа в all_asset_paths (сверка состава раздачи)",
		AudioManager.GALLOP_HERD_LOOP in paths and AudioManager.GALLOP_LONE_LOOP in paths)
	var h: AudioStream = AudioManager._gallop_stream(AudioManager.Gallop.HERD)
	var l: AudioStream = AudioManager._gallop_stream(AudioManager.Gallop.LONE)
	var ok3: bool = h is AudioStreamWAV and l is AudioStreamWAV
	if ok3:
		for s in [h, l]:
			var w := s as AudioStreamWAV
			var frames: int = int(round(w.get_length() * float(w.mix_rate)))
			ok3 = ok3 and w.loop_mode == AudioStreamWAV.LOOP_FORWARD and w.loop_begin == 0 \
				and absi(w.loop_end - frames) <= 2
	verdict("A3 лупы — WAV, зациклены по всей длине", ok3,
		"табун %.2f с, одиночка %.2f с" % [h.get_length() if h else 0.0, l.get_length() if l else 0.0])
	var cry_max := 0.0
	for f in (AudioManager.SFX_BANK["cav_charge_cry"] as Array):
		cry_max = maxf(cry_max, (load(AudioManager.sfx_path(String(f))) as AudioStream).get_length())
	verdict("A4 длительности: лупы 7-9 с, клич короче 1.2 с",
		h != null and l != null and h.get_length() > 7.0 and h.get_length() < 9.0
		and l.get_length() > 7.0 and l.get_length() < 9.0 and cry_max < 1.2,
		"клич до %.2f с" % cry_max)
	verdict("A5 новые категории тянут расстройку из AudioManager.rng",
		bool((AudioManager.SFX_LIMITS["cav_charge_cry"] as Dictionary).get("rng_pitch", false))
		and bool((AudioManager.SFX_LIMITS["cav_gallop_burst"] as Dictionary).get("rng_pitch", false))
		and bool((AudioManager.SFX_LIMITS["cav_charge_cry"] as Dictionary).get("shuffle", false)))

# ─────────────────────────────────────────────────────────────────────────────
func _b_herd() -> void:
	print("\n═════ B. ТАБУН ═════")
	var at: Vector3 = _free_spot(main.PLAYER_BASE_ANCHOR + Vector3(50.0, 0.0, 40.0))
	_wipe(at, 40.0)
	var sid: int = _squad("horseman", F, at, 12)
	_look(at)
	await pframes(6)
	_move(sid, at + Vector3(30.0, 0.0, 0.0))
	var t: int = await _wait_voice(AudioManager.Gallop.HERD, sid)
	var rec: Dictionary = AudioManager.gallop_voice(AudioManager.Gallop.HERD)
	verdict("B1 идущий отряд всадников звучит галопом-табуном (≤ 240 физкадров)",
		t >= 0, "через %d физкадров, обходов %d" % [t, AudioManager.gallop_reports])
	verdict("B2 марш пехоты отряд конницы не озвучивает",
		not AudioManager._march.has(sid), "в марше %s" % str(AudioManager._march.keys()))
	verdict("B3 режим 2 — три слоя с разным питчем, громкость к цели > 0",
		not rec.is_empty() and int(rec["layers"]) == AudioManager.GALLOP_LAYERS
		and float(rec["target"]) > 0.0, "запись %s" % str(rec))
	_Opt.cav_gallop_audio = 1
	await pframes(30)
	rec = AudioManager.gallop_voice(AudioManager.Gallop.HERD)
	verdict("B4 режим 1 — цельный луп (один голос)", not rec.is_empty() and int(rec["layers"]) == 1
		and AudioManager.gallop_voices_used() >= 1)
	_Opt.cav_gallop_audio = 0
	await pframes(30)
	verdict("B5 режим 0 — галопа нет, всадники снова в марше пехоты",
		AudioManager.gallop_voice(AudioManager.Gallop.HERD).is_empty() and AudioManager._march.has(sid),
		"марш %s" % str(AudioManager._march.keys()))
	_Opt.cav_gallop_audio = 2
	_kill([sid])
	await pframes(30)
	verdict("B6 отряд выбит — табун уходит в затухание",
		AudioManager.gallop_voice(AudioManager.Gallop.HERD).is_empty())
	# Кабаны орды: рядом стоят свои копейщики (глаза против тумана)
	var eye: int = _squad("spearman", F, at + Vector3(0, 0, -8), 6)
	var gr: int = _squad("goblin_rider", GOB, at + Vector3(0, 0, 4), 10)
	await pframes(6)
	_move(gr, at + Vector3(25.0, 0.0, 4.0))
	var t2: int = await _wait_voice(AudioManager.Gallop.HERD, gr)
	verdict("B7 кабаны орды на ходу — тоже табун", t2 >= 0, "через %d физкадров" % t2)
	_kill([eye, gr])
	await pframes(30)

# ─────────────────────────────────────────────────────────────────────────────
func _c_lone() -> void:
	print("\n═════ C. ОДИНОЧКИ И ОТХОД ═════")
	var at: Vector3 = _free_spot(main.PLAYER_BASE_ANCHOR + Vector3(-50.0, 0.0, 40.0))
	_wipe(at, 40.0)
	var s3: int = _squad("horseman", F, at, 3)
	_look(at)
	await pframes(6)
	_move(s3, at + Vector3(30.0, 0.0, 0.0))
	var t: int = await _wait_voice(AudioManager.Gallop.LONE, s3)
	verdict("C1 остаток из трёх всадников на ходу — одиночный галоп",
		t >= 0 and AudioManager.gallop_voice(AudioManager.Gallop.HERD).is_empty(), "через %d" % t)
	var rec: Dictionary = AudioManager.gallop_voice(AudioManager.Gallop.LONE)
	verdict("C2 одиночка — один голос, тише табуна",
		not rec.is_empty() and int(rec["layers"]) == 1
		and AudioManager.GALLOP_LONE_DB < AudioManager.GALLOP_HERD_DB)
	_kill([s3])
	await pframes(30)
	var s12: int = _squad("horseman", F, at, 12)
	await pframes(6)
	for u in _members(s12):
		(u as Unit).retreating = true
	_move(s12, at + Vector3(-30.0, 0.0, 0.0), true)
	var t2: int = await _wait_voice(AudioManager.Gallop.LONE, s12)
	verdict("C3 отходящий полный отряд — одиночный галоп, а не табун", t2 >= 0, "через %d" % t2)
	_kill([s12])
	await pframes(30)

# ─────────────────────────────────────────────────────────────────────────────
func _d_charge() -> void:
	print("\n═════ D. РАЗГОН ═════")
	var at: Vector3 = _free_spot(main.PLAYER_BASE_ANCHOR + Vector3(50.0, 0.0, -40.0))
	_wipe(at, 40.0)
	var sid: int = _squad("horseman", F, at, 12)
	_look(at)
	await pframes(6)
	_move(sid, at + Vector3(40.0, 0.0, 0.0))
	await _wait_voice(AudioManager.Gallop.HERD, sid)
	await pframes(20)
	var rec0: Dictionary = AudioManager.gallop_voice(AudioManager.Gallop.HERD).duplicate()
	AudioManager._squad_voice_last.clear()
	# Замораживаем бойцов на ходу и взводим разгон: тик их не сбросит
	for u in _members(sid):
		(u as Unit).set_tick(false)
		(u as Unit).is_charging = true
	await pframes(30)
	var rec: Dictionary = AudioManager.gallop_voice(AudioManager.Gallop.HERD)
	var p_ok := false
	if not rec.is_empty():
		var p: AudioStreamPlayer3D = AudioManager._gallop_pool[int((rec["players"] as Array)[0])]
		p_ok = absf(p.pitch_scale - float(AudioManager.GALLOP_LAYER_PITCH[0]) * AudioManager.GALLOP_CHARGE_PITCH) < 0.001
	verdict("D1 разгон — табун громче (+GALLOP_CHARGE_DB к цели) и чаще (питч ×1.08)",
		not rec.is_empty() and bool(rec["charge"]) and p_ok
		and AudioManager.GALLOP_CHARGE_DB > 0.0
		and float(rec["target"]) > float(rec0.get("target", 0.0))
			* lerpf(1.0, db_to_linear(AudioManager.GALLOP_CHARGE_DB), 0.8),
		"цель %.2f → %.2f" % [float(rec0.get("target", 0.0)), float(rec.get("target", 0.0))])
	verdict("D2 начало рывка открыло окно клича отряда", _win(sid, AudioManager.SLOT_CAV_CRY))
	for u in _members(sid):
		(u as Unit).is_charging = false
		(u as Unit).set_tick(true)
	_kill([sid])
	await pframes(30)

# ─────────────────────────────────────────────────────────────────────────────
func _e_cry() -> void:
	print("\n═════ E. КЛИЧ ═════")
	var at: Vector3 = _free_spot(main.PLAYER_BASE_ANCHOR + Vector3(-50.0, 0.0, -40.0))
	_wipe(at, 30.0)
	var h: int = _squad("horseman", F, at, 6)
	var hr: int = _squad("horseman", R, at + Vector3(0, 0, 6), 6)
	var gr: int = _squad("goblin_rider", GOB, at + Vector3(0, 0, -6), 6)
	_look(at)
	await pframes(6)
	AudioManager._squad_voice_last.clear()
	var c0: int = AudioManager.cav_cry_calls
	AudioManager.cav_attack_order([h, hr, gr])
	var c1: int = AudioManager.cav_cry_calls
	verdict("E1 приказ атаки — окно клича у всадников людей (игрок и красный), не у кабанов",
		_win(h, AudioManager.SLOT_CAV_CRY) and _win(hr, AudioManager.SLOT_CAV_CRY)
		and not _win(gr, AudioManager.SLOT_CAV_CRY) and c1 - c0 == 2, "позвано %d" % (c1 - c0))
	var sv: int = AudioManager.squad_voice_calls
	AudioManager.cav_attack_order([h])
	verdict("E2 повтор в окне не открывает нового (окно %.0f с)" % AudioManager.CAV_CRY_GAP,
		AudioManager.squad_voice_calls == sv)
	# «Иногда»: все три повода — жребий строго между 0 и 1, окно не короче 3 с
	var ch: Array = [AudioManager.CAV_CRY_ORDER_CHANCE, AudioManager.CAV_CRY_CHARGE_CHANCE,
		AudioManager.CAV_CRY_CLASH_CHANCE]
	var ok3 := AudioManager.CAV_CRY_GAP >= 3.0
	for c in ch:
		ok3 = ok3 and float(c) > 0.0 and float(c) < 1.0
	verdict("E3 клич «иногда»: шансы приказа/рывка/удара в (0, 1), окно ≥ 3 с", ok3, str(ch))
	_Opt.cav_charge_cry = false
	AudioManager._squad_voice_last.clear()
	AudioManager.cav_attack_order([h])
	verdict("E4 ручка cav_charge_cry выключает клич", not _win(h, AudioManager.SLOT_CAV_CRY))
	_Opt.cav_charge_cry = true
	var src: String = FileAccess.get_file_as_string("res://scripts/SelectionManager.gd")
	verdict("E5 приказ атаки ПКМ зовёт cav_attack_order рядом с order_voice",
		src.find("AudioManager.cav_attack_order(atk_squads)") > src.find("AudioManager.order_voice(selected_combat_squad_count(), true)")
		and src.find("AudioManager.order_voice(selected_combat_squad_count(), true)") > 0)
	_kill([h, hr, gr])
	await pframes(20)

# ─────────────────────────────────────────────────────────────────────────────
func _f_clash() -> void:
	print("\n═════ F. СТОЛКНОВЕНИЕ ═════")
	var at: Vector3 = _free_spot(main.PLAYER_BASE_ANCHOR + Vector3(0.0, 0.0, 70.0))
	_wipe(at, 30.0)
	AudioManager._squad_voice_last.clear()
	AudioManager.cav_clash(501, "horseman", F, at)
	AudioManager.cav_clash(502, "goblin_rider", GOB, at)
	AudioManager.cav_clash(503, "warrior", F, at)
	verdict("F1 удар копыт у всадников и кабанов, клич — только у всадников, пехоте ничего",
		_win(501, AudioManager.SLOT_CAV_GALLOP) and _win(501, AudioManager.SLOT_CAV_CRY)
		and _win(502, AudioManager.SLOT_CAV_GALLOP) and not _win(502, AudioManager.SLOT_CAV_CRY)
		and not _win(503, AudioManager.SLOT_CAV_GALLOP) and not _win(503, AudioManager.SLOT_CAV_CRY))
	var a: int = _squad("horseman", F, at + Vector3(0, 0, -3.0), 6)
	var b: int = _squad("warrior", R, at + Vector3(0, 0, 3.0), 12)
	_look(at)
	await pframes(4)
	AudioManager._squad_voice_last.clear()
	GameManager.squad_attack_squad(a, b, true)
	GameManager.squad_attack_squad(b, a, true)
	var on0: int = GameManager.clash_onsets
	var t := 0
	while t < 600 and not _win(a, AudioManager.SLOT_CAV_GALLOP):
		await pframes(1)
		t += 1
	verdict("F2 живой контакт всадников — столкновение открыло окно удара копыт (≤ 600 физкадров)",
		_win(a, AudioManager.SLOT_CAV_GALLOP), "столкновений %d за %d" % [GameManager.clash_onsets - on0, t])
	_kill([a, b])
	await pframes(20)

# ─────────────────────────────────────────────────────────────────────────────
## RMS (дБ) потока на шине-зонде за sec секунд: каждый плеер — (поток, громкость,
## питч, старт)
func _measure(specs: Array, sec: float, peak100: bool = false) -> float:
	var idx := AudioServer.get_bus_index("CavProbe")
	if idx < 0:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, "CavProbe")
		var cap0 := AudioEffectCapture.new()
		cap0.buffer_length = 4.0
		AudioServer.add_bus_effect(idx, cap0)
	var cap: AudioEffectCapture = AudioServer.get_bus_effect(idx, 0)
	var players: Array = []
	for s in specs:
		var p := AudioStreamPlayer.new()
		p.bus = "CavProbe"
		p.stream = s[0]
		p.volume_db = float(s[1])
		p.pitch_scale = float(s[2])
		add_child(p)
		players.append([p, float(s[3])])
	cap.clear_buffer()
	for pp in players:
		(pp[0] as AudioStreamPlayer).play(float(pp[1]))
	var acc := 0.0
	var n := 0
	var win_acc := 0.0
	var win_n := 0
	var win_len: int = int(AudioServer.get_mix_rate() * 0.1)
	var best := 0.0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(sec * 1000.0):
		await get_tree().process_frame
		var av := cap.get_frames_available()
		if av > 0:
			for v in cap.get_buffer(av):
				var m: float = (v.x + v.y) * 0.5
				acc += m * m
				n += 1
				win_acc += m * m
				win_n += 1
				if win_n >= win_len:
					best = maxf(best, win_acc / float(win_n))
					win_acc = 0.0
					win_n = 0
	for pp in players:
		(pp[0] as AudioStreamPlayer).queue_free()
	if peak100:
		return 10.0 * log(maxf(best, 1e-12)) / log(10.0)
	return 10.0 * log(maxf(acc / float(maxi(n, 1)), 1e-12)) / log(10.0)

func _g_levels() -> void:
	print("\n═════ G. ГРОМКОСТИ (PCM) ═════")
	var herd: AudioStream = AudioManager._gallop_stream(AudioManager.Gallop.HERD)
	var lone: AudioStream = AudioManager._gallop_stream(AudioManager.Gallop.LONE)
	var run: AudioStream = AudioManager._stream(AudioManager.MARCH_RUN_LOOP)
	AudioManager._loop(run, AudioManager.MARCH_RUN_START_SEC)
	var L: float = herd.get_length()
	var boost: float = AudioManager.gallop_boost_db()
	var single: float = await _measure([[herd, AudioManager.GALLOP_HERD_DB + boost, 1.0, 0.5]], 3.0)
	var lay: Array = []
	for li in range(AudioManager.GALLOP_LAYERS):
		lay.append([herd, AudioManager.GALLOP_LAYER_DB + boost, float(AudioManager.GALLOP_LAYER_PITCH[li]),
			float(AudioManager.GALLOP_LAYER_PHASE[li]) * L + 0.5])
	var layered: float = await _measure(lay, 3.0)
	var lone_db: float = await _measure([[lone, AudioManager.GALLOP_LONE_DB + boost, 1.0, 0.0]], 3.0)
	var run_db: float = await _measure([[run, AudioManager.MARCH_RUN_DB, AudioManager.MARCH_RUN_PITCH,
		AudioManager.MARCH_RUN_START_SEC]], 3.0)
	var hit: AudioStream = AudioManager._stream(AudioManager.sfx_path("Sword_hit_armor 1.mp3"))
	var hit_pk: float = await _measure([[hit, float((AudioManager.SFX_LIMITS["sword_hit"] as Dictionary)["db"]), 1.0, 0.0]], 1.2, true)
	var cry: AudioStream = load(AudioManager.sfx_path("cav_charge_cry_1.wav"))
	var cry_pk: float = await _measure([[cry, float((AudioManager.SFX_LIMITS["cav_charge_cry"] as Dictionary)["db"]), 1.0, 0.0]], 1.0, true)
	var bu: AudioStream = load(AudioManager.sfx_path("cav_gallop_burst_2.wav"))
	var bu_pk: float = await _measure([[bu, float((AudioManager.SFX_LIMITS["cav_gallop_burst"] as Dictionary)["db"]), 1.0, 0.0]], 1.6, true)
	print("  RMS: табун цельный %.1f, слоями %.1f, одиночка %.1f, бег пехоты %.1f дБ; пик 100 мс: sword_hit %.1f, клич %.1f, удар копыт %.1f" % [
		single, layered, lone_db, run_db, hit_pk, cry_pk, bu_pk])
	if single < -90.0 or run_db < -90.0:
		verdict("G0 шина-зонд слышит (dummy-драйвер микширует)", false, "тишина")
		return
	# 01.12.2026 (gallop_loud): владелец снял «табун тише бега» — скачка обязана
	# читаться; без ручки — прежнее правило 13.11
	var hi: float = AudioManager.GALLOP_LOUD_DB + 2.0 if boost > 0.0 else 0.0
	var lo: float = 2.0 if boost > 0.0 else -8.0
	verdict("G1 табун слышен относительно бега пехоты (%+.0f…%+.0f дБ от бега)" % [lo, hi],
		single < run_db + hi and single > run_db + lo and layered < run_db + hi and layered > run_db + lo,
		"цельный %+.1f, слоями %+.1f дБ к бегу" % [single - run_db, layered - run_db])
	verdict("G2 три слоя по −4.77 дБ дают уровень цельного лупа (±1.5 дБ: сумма некогерентна)",
		absf(layered - single) < 1.5, "%.1f против %.1f" % [layered, single])
	verdict("G3 одиночка тише табуна", lone_db < single, "%.1f против %.1f" % [lone_db, single])
	verdict("G4 клич и удар копыт тише попадания мечом (пик 100 мс)",
		cry_pk < hit_pk and bu_pk < hit_pk, "клич %+.1f, копыта %+.1f дБ к sword_hit" % [cry_pk - hit_pk, bu_pk - hit_pk])
	verdict("G5 разгон табуна не громче бега пехоты больше чем на %.0f дБ" % (hi + 1.0 if boost > 0.0 else 1.0),
		single + AudioManager.GALLOP_CHARGE_DB < run_db + (hi + 1.0 if boost > 0.0 else 1.0),
		"%.1f против %.1f" % [single + AudioManager.GALLOP_CHARGE_DB, run_db])
