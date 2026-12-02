extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ГАЛОП КОННИЦЫ ОБРЫВКАМИ» (01.12.2026). Измеритель, вердиктов нет.
## Отряд всадников скачет, камера ведёт его (как игрок, следящий за конницей),
## на шине SFX — AudioEffectCapture (dummy-драйвер микширует PCM). Печатает по
## фазам: сколько раз голос табуна/одиночки сменился (новый запуск/хвост),
## смены рода HERD↔LONE, кадры «скачет, а голоса нет», плееры голоса, которые
## не играют, и окна 100 мс шины: среднее RMS, доля провалов глубже 10 дБ от
## медианы.
##   <godot> --headless --path . res://qa_gallop/Probe.tscn -- nowait=1 [only=mac]
## Фазы: m — марш 12 всадников на 150 м; a — атака на мечников (разгон,
## удар, «вольно»); c — две группы рядом (раздача голоса между отрядами);
## s — камера стоит, отряд проносится мимо.
## ═══════════════════════════════════════════════════════════════════════════

const _Opt := preload("res://scripts/perf_config.gd")
const F := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY

var main = null
var _only := "macs"
var _cap: AudioEffectCapture = null
var _cap_bus := -1
var _cap_fx := -1
# Покадровый сбор
var _rec_on := false
var _follow: int = -1
var _win_acc := 0.0
var _win_n := 0
var _win_len := 4410
var _wins: Array = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 600 с")
		_end())

func _end() -> void:
	if _cap_bus >= 0 and _cap_fx >= 0:
		AudioServer.remove_bus_effect(_cap_bus, _cap_fx)
		_cap_fx = -1
	print("\n═════ ЗОНД qa_gallop: конец ═════")
	get_tree().quit()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _process(_d: float) -> void:
	if _cap == null:
		return
	var av := _cap.get_frames_available()
	if av <= 0:
		return
	var buf: PackedVector2Array = _cap.get_buffer(av)
	if not _rec_on:
		return
	for v in buf:
		var m: float = (v.x + v.y) * 0.5
		_win_acc += m * m
		_win_n += 1
		if _win_n >= _win_len:
			_wins.append(_win_acc / float(_win_n))
			_win_acc = 0.0
			_win_n = 0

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
		var p: Vector3 = at + Vector3((float(i % cols) - float(cols - 1) * 0.5) * 1.4, 0.0, float(i / cols) * 1.4)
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

func _kill_all(at: Vector3, r: float) -> void:
	for u in GameManager._live_units.duplicate():
		if is_instance_valid(u) and not (u as Unit).is_dead() \
				and (u as Node3D).global_position.distance_to(at) < r:
			(u as Unit).take_damage(1.0e12)

func _wipe(at: Vector3, r: float) -> void:
	main._clear_area_of_resources(at, r)
	main._clear_trees(at, r)
	_kill_all(at, r)

func _centre(sid: int) -> Vector3:
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	return Vector3(c.x, 0.0, c.y) if c.is_finite() else Vector3.ZERO

func _move(sid: int, to: Vector3) -> void:
	var c: Vector3 = _centre(sid)
	for u in _members(sid):
		(u as Unit).command_move(to + ((u as Unit).global_position - c), false,
			Vector3.ZERO, false, true)

func _moving_frac(sid: int) -> float:
	var m: Array = _members(sid)
	if m.is_empty():
		return 0.0
	var k := 0
	for u in m:
		if (u as Unit).moved_recently() and (u as Unit)._mv_speed >= 2.0:
			k += 1
	return float(k) / float(m.size())

func _ensure_capture() -> void:
	if _cap != null:
		return
	_cap_bus = AudioServer.get_bus_index("SFX")
	if _cap_bus < 0:
		print("  нет шины SFX")
		return
	_cap = AudioEffectCapture.new()
	_cap.buffer_length = 2.0
	_cap_fx = AudioServer.get_bus_effect_count(_cap_bus)
	AudioServer.add_bus_effect(_cap_bus, _cap, _cap_fx)
	_win_len = int(AudioServer.get_mix_rate() * 0.1)

func _run() -> void:
	seed(1201)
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
	_ensure_capture()
	print("  режим галопа %d, gallop_fix %s, HERD_DB %.1f, слой %.2f, LONE %.1f, зум %.2f, драйвер %s" % [
		_Opt.cav_gallop_audio, str(_Opt.gallop_fix), AudioManager.GALLOP_HERD_DB,
		AudioManager.GALLOP_LAYER_DB, AudioManager.GALLOP_LONE_FIX_DB, GameManager.view_zoom(),
		AudioServer.get_driver_name()])
	var base: Vector3 = main.PLAYER_BASE_ANCHOR
	if "m" in _only: await _phase_march(base + Vector3(-60.0, 0.0, 60.0))
	if "a" in _only: await _phase_attack(base + Vector3(60.0, 0.0, 60.0))
	if "c" in _only: await _phase_pair(base + Vector3(-60.0, 0.0, -60.0))
	if "s" in _only: await _phase_static(base + Vector3(60.0, 0.0, -60.0))
	_end()

# ─── общий сборщик ──────────────────────────────────────────────────────────
## Ведёт phys кадров: камера на отряде follow (или стоит), считает события
func _collect(tag: String, sids: Array, frames: int, follow: int, move_check: int) -> void:
	_wins.clear()
	_win_acc = 0.0
	_win_n = 0
	if _cap != null:
		_cap.clear_buffer()
	_rec_on = true
	var last_players := {}   # kind → players array (ссылка)
	var last_kind := 0
	var starts := 0
	var kind_flips := 0
	var silent_moving := 0
	var moving_frames := 0
	var not_playing := 0
	var voiced := 0
	var pos_jumps := 0
	var last_pos := {}
	var gains: Array = []
	var stray_ep := 0
	var stray_frames := 0
	var stray_on := false
	for f in range(frames):
		if follow >= 0:
			var c: Vector3 = _centre(follow)
			if c != Vector3.ZERO and main._camera != null:
				main._camera.jump_to(c)
		await pframes(1)
		var mv: bool = move_check >= 0 and _moving_frac(move_check) >= 0.5
		if mv:
			moving_frames += 1
		var any := false
		var cur_kind := 0
		for kind in [AudioManager.Gallop.HERD, AudioManager.Gallop.LONE]:
			var rec: Dictionary = AudioManager.gallop_voice(kind)
			if rec.is_empty():
				last_players.erase(kind)
				continue
			if not sids.has(absi(int(rec["sid"]))):
				continue
			var pl: Array = rec["players"]
			var prev: Variant = last_players.get(kind)
			if prev == null or not is_same(prev, pl):
				starts += 1
				if starts <= 12:
					var fp: Vector3 = AudioManager.march_focus()
					var ds: Array = []
					for s0 in sids:
						var cc: Vector3 = _centre(int(s0))
						ds.append("%d:%.1f" % [int(s0), Vector2(cc.x - fp.x, cc.z - fp.z).length()])
					print("    кадр %d: голос рода %d → отряд %d, до фокуса %s, запись %s" % [
						f, kind, int(rec["sid"]), str(ds), str(AudioManager.gallop_last.map(
							func(e): return "%d/%d" % [int(e["sid"]), int(e["kind"])]))])
			last_players[kind] = pl
			var g: float = float(rec["gain"])
			if g > 0.05:
				any = true
				cur_kind = kind
			gains.append(g)
			for pi in pl:
				var p: AudioStreamPlayer3D = AudioManager._gallop_pool[int(pi)]
				if not p.playing:
					not_playing += 1
				else:
					var pp: float = p.get_playback_position()
					var lp: Variant = last_pos.get(int(pi))
					if lp != null and pp < float(lp) and float(lp) - pp < 6.0:
						pos_jumps += 1   # отмотка назад не на шве петли
					last_pos[int(pi)] = pp
		var lrec: Dictionary = AudioManager.gallop_voice(AudioManager.Gallop.LONE)
		var st_now: bool = not lrec.is_empty() and int(lrec["sid"]) < 0 and float(lrec["target"]) > 0.0
		if st_now:
			stray_frames += 1
			if not stray_on:
				stray_ep += 1
		stray_on = st_now
		if any:
			voiced += 1
			if last_kind != 0 and cur_kind != last_kind:
				kind_flips += 1
			last_kind = cur_kind
		elif mv:
			silent_moving += 1
	_rec_on = false
	# окна шины
	var dbs: Array = []
	for w in _wins:
		dbs.append(10.0 * log(maxf(float(w), 1e-12)) / log(10.0))
	var mean_db := -120.0
	var med := -120.0
	var gaps := 0
	var loud: Array = []
	for d in dbs:
		if float(d) > -80.0:
			loud.append(d)
	if not loud.is_empty():
		var s: Array = loud.duplicate()
		s.sort()
		med = float(s[s.size() / 2])
		var acc := 0.0
		for d in loud:
			acc += pow(10.0, float(d) / 10.0)
		mean_db = 10.0 * log(acc / float(loud.size())) / log(10.0)
		for d in loud:
			if float(d) < med - 10.0:
				gaps += 1
	var silent_w := dbs.size() - loud.size()
	var gsum := 0.0
	for g in gains:
		gsum += float(g)
	print("  [%s] физкадров %d: на ходу %d, со звуком %d, на ходу БЕЗ звука %d; запусков голоса %d, смен HERD↔LONE %d; плеер не играет %d кадр×голос; отмоток назад %d; средняя доля громкости %.2f" % [
		tag, frames, moving_frames, voiced, silent_moving, starts, kind_flips, not_playing,
		pos_jumps, gsum / float(maxi(gains.size(), 1))])
	print("  [%s] одиночка-отбившийся поверх: включений %d, кадров %d" % [tag, stray_ep, stray_frames])
	print("  [%s] шина SFX окон 100 мс %d: тихих (< −80 дБ) %d, RMS %.1f дБ, медиана %.1f, провалов > 10 дБ %d (%.1f %%)" % [
		tag, dbs.size(), silent_w, mean_db, med, gaps, 100.0 * float(gaps) / float(maxi(loud.size(), 1))])

func _phase_march(at: Vector3) -> void:
	print("\n═════ M. МАРШ 12 всадников, камера ведёт отряд ═════")
	_wipe(at, 60.0)
	var sid: int = _squad("horseman", F, at, 12)
	await pframes(10)
	_move(sid, at + Vector3(0.0, 0.0, -150.0))
	await _collect("марш", [sid], 900, sid, sid)
	_kill_all(_centre(sid), 30.0)
	await pframes(40)

func _phase_attack(at: Vector3) -> void:
	print("\n═════ A. АТАКА на мечников (разгон, удар, отход) ═════")
	_wipe(at, 70.0)
	var sid: int = _squad("horseman", F, at, 12)
	var foe: int = _squad("warrior", R, at + Vector3(0.0, 0.0, -45.0), 24, 8)
	await pframes(10)
	GameManager.squad_attack_squad(sid, foe, true)
	await _collect("атака", [sid], 1200, sid, sid)
	_kill_all(at + Vector3(0, 0, -25), 60.0)
	await pframes(40)

func _phase_pair(at: Vector3) -> void:
	print("\n═════ C. ДВА ОТРЯДА РЯДОМ ═════")
	_wipe(at, 60.0)
	var ids: Array = []
	for k in range(4):
		ids.append(_squad("horseman", F, at + Vector3(float(k) * 5.0 - 7.5, 0.0, float(k % 2) * 4.0), 10, 5))
	await pframes(10)
	# Все в одну точку: центры сходятся в окне полной громкости
	for k in range(4):
		_move(int(ids[k]), at + Vector3(0.0, 0.0, 150.0))
	await _collect("группа", ids, 900, int(ids[0]), int(ids[0]))
	_kill_all(_centre(int(ids[0])), 50.0)
	await pframes(40)

func _phase_static(at: Vector3) -> void:
	print("\n═════ S. КАМЕРА СТОИТ, отряд проносится мимо ═════")
	_wipe(at, 60.0)
	var sid: int = _squad("horseman", F, at + Vector3(-50.0, 0.0, 0.0), 12)
	if main._camera != null:
		main._camera.jump_to(at)
	await pframes(10)
	_move(sid, at + Vector3(60.0, 0.0, 0.0))
	await _collect("мимо", [sid], 900, -1, sid)
	_kill_all(at, 70.0)
	await pframes(20)
