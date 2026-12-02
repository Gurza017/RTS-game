extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_troll_cycle — ЦИКЛ ДУБИНЫ ТРОЛЛЯ И ТУША С ДУБИНОЙ (01.12.2026)
## Ручки perf_config.troll_windup_cycle / troll_club_parts.
##   A1 перед КАЖДЫМ ударом — замах (лента Windup) не короче TROLL_WINDUP_SEC
##   A2 темп ударов прежний: шаг между ударами серии ≈ пауза удара (замах в ней)
##   A3 серия из TROLL_SWINGS ударов, затем одышка (Recovery)
##   A4 одышка — ПОСЛЕ доигранной ленты последнего удара (≥ TROLL_ATTACK_ANIM_SEC)
##   A5 одышка не перебивается: ни удара, ни замаха, стоит на месте, длится
##      TROLL_REST_SEC; после неё — снова замах и удар
##   A6 ленты в деле: windup, attack, recovery поставлены; idle/walk/death в наборе
##   B1 гибель на замахе: удара после смерти нет, одышка/замах сняты
##   B2 туша несёт обломки дубины (ClubPart1/2): непрозрачных пикселей больше,
##      чем у голой ленты Troll_Dead, в первом и в последнем кадре
## Запуск: <godot> --headless --path . res://qa_troll_cycle/Test.tscn -- nowait=1
##         A/B: -- knob=troll_windup_cycle:false (A1/A4 краснеют)
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Troll := preload("res://scripts/goblin/Troll.gd")
const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 240 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_troll_cycle: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn_squad(kind: String, at: Vector3, n: int) -> Array:
	var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, kind)
	var men: Array = []
	var scene: PackedScene = Building.PRELOAD_SCENES[kind]
	for i in range(n):
		var u: Unit = scene.instantiate()
		u.faction = Constants.FACTION_PLAYER
		main.world_add(u)
		var px: float = at.x + float(i % 6) * 0.7 - 2.1
		var pz: float = at.z + float(i / 6) * 0.7
		u.global_position = Vector3(px, GameManager.get_terrain_height(px, pz), pz)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _alive(arr: Array) -> Unit:
	for m in arr:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			return m
	return null

func _run() -> void:
	_Opt.lair_guard_x3 = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	GameManager.call_deferred("thaw_lairs_now")
	await frames(8)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await pframes(4)
	var lair = GameManager.troll_lair
	if lair == null:
		verdict("A0 логово есть", false)
		_finish()
		return
	lair.set("aggro_enabled", false)
	var troll = null
	for t in lair.trolls:
		if is_instance_valid(t):
			troll = t
			break
	if troll == null:
		verdict("A0 тролль есть", false)
		_finish()
		return
	# Прочие тролли не вмешиваются
	for t in lair.trolls:
		if is_instance_valid(t) and t != troll:
			(t as Unit).set_tick(false)
	var tp: Vector3 = (troll as Node3D).global_position
	# Крепкий строй: копейщики в «Защите» вплотную, запас жизни раздут, чтобы
	# серия шла несколько циклов на одной цели
	var sp: Array = _spawn_squad("spearman", tp + Vector3(0.0, 0.0, 5.5), 24)
	for m in sp[1]:
		(m as Unit).set_stance("defense")
		(m as Unit).max_health *= 40.0
		(m as Unit).current_health = (m as Unit).max_health
		(m as Unit).set_tick(false)
	await pframes(2)
	troll.command_attack(sp[1][0], true, false)
	var cyc: bool = _Opt.troll_windup_cycle
	var hz: float = float(Engine.physics_ticks_per_second)
	# Журнал по физкадрам: начало замаха, удар, начало одышки
	var f := 0
	var w0: int = troll.windups
	var s0: int = troll.strikes
	var r0: int = troll.rests
	var last_w_f := -1
	var strike_f: Array = []
	var wind_before: Array = []       # длина замаха перед каждым ударом, с
	var rest_f: Array = []
	var gap_to_rest: Array = []       # от последнего удара до одышки, с
	var anims: Dictionary = {}
	var rest_bad := 0                 # удар/замах внутри одышки
	var rest_move := 0.0
	var rest_len: Array = []
	var in_rest := false
	var rest_start_f := 0
	var rest_pos := Vector3.ZERO
	var after_rest_wind := false
	var after_rest_strike := false
	while f < int(hz * 30.0):
		await get_tree().physics_frame
		f += 1
		if troll.is_dead():
			break
		anims[String(troll._anim_name)] = true
		if troll.windups > w0:
			w0 = troll.windups
			last_w_f = f
			if in_rest:
				rest_bad += 1
			elif rest_f.size() > 0:
				after_rest_wind = true
		if troll.strikes > s0:
			s0 = troll.strikes
			if in_rest:
				rest_bad += 1
			strike_f.append(f)
			wind_before.append(float(f - last_w_f) / hz if last_w_f >= 0 else -1.0)
			if rest_f.size() > 0 and (after_rest_wind or not cyc) and int(rest_f[-1]) < f:
				after_rest_strike = true
		if troll.rests > r0:
			r0 = troll.rests
			rest_f.append(f)
			if not strike_f.is_empty():
				gap_to_rest.append(float(f - int(strike_f[-1])) / hz)
		var wd: bool = troll.is_winded()
		if wd and not in_rest:
			in_rest = true
			rest_start_f = f
			rest_pos = troll.global_position
		elif wd:
			rest_move = maxf(rest_move, troll.global_position.distance_to(rest_pos))
		elif in_rest:
			in_rest = false
			rest_len.append(float(f - rest_start_f) / hz)
		if rest_f.size() >= 2 and after_rest_strike:
			break
	# Шаги между ударами ВНУТРИ серии (без шага через одышку)
	var gaps: Array = []
	for k in range(1, strike_f.size()):
		var a: int = int(strike_f[k - 1])
		var b: int = int(strike_f[k])
		var crosses := false
		for rf in rest_f:
			if int(rf) >= a and int(rf) <= b:
				crosses = true
		if not crosses:
			gaps.append(float(b - a) / hz)
	var cd: float = troll._effective_cooldown()
	var gmean := 0.0
	for g in gaps:
		gmean += float(g)
	gmean = gmean / maxf(1.0, float(gaps.size()))
	var wmin := 99.0
	for w in wind_before:
		wmin = minf(wmin, float(w))
	print("  ударов %d, замахов %d, одышек %d; замах перед ударом %s с; шаг в серии %s с (пауза удара %.2f); от удара до одышки %s с; одышка %s с; ленты %s" % [
		strike_f.size(), troll.windups, rest_f.size(), str(wind_before.map(func(x): return snappedf(x, 0.01))),
		str(gaps.map(func(x): return snappedf(x, 0.01))), cd, str(gap_to_rest.map(func(x): return snappedf(x, 0.01))),
		str(rest_len.map(func(x): return snappedf(x, 0.01))), str(anims.keys())])
	if cyc:
		verdict("A1 перед каждым ударом — замах ≥ %.2f с" % (_GobCfg.TROLL_WINDUP_SEC * 0.9),
			strike_f.size() >= 3 and wmin >= _GobCfg.TROLL_WINDUP_SEC * 0.9, "кратчайший %.2f с" % wmin)
	else:
		verdict("A1 (ручка выкл) прежний цикл — удар без замаха", troll.windups == 0, "замахов %d" % troll.windups)
	verdict("A2 темп прежний: шаг ударов в серии ≈ пауза удара (±15 %)",
		gaps.size() >= 2 and absf(gmean - cd) <= cd * 0.15, "средний %.2f против %.2f" % [gmean, cd])
	var series_ok: bool = rest_f.size() >= 1 and strike_f.size() >= _GobCfg.TROLL_SWINGS
	if series_ok:
		var n_before: int = 0
		for sf in strike_f:
			if int(sf) <= int(rest_f[0]):
				n_before += 1
		series_ok = n_before == _GobCfg.TROLL_SWINGS
	verdict("A3 серия из %d ударов, затем одышка" % _GobCfg.TROLL_SWINGS, series_ok,
		"одышек %d, ударов %d" % [rest_f.size(), strike_f.size()])
	var g_min := 99.0
	for g2 in gap_to_rest:
		g_min = minf(g_min, float(g2))
	if cyc:
		verdict("A4 одышка — после доигранной ленты удара (≥ %.2f с)" % (_GobCfg.TROLL_ATTACK_ANIM_SEC * 0.9),
			not gap_to_rest.is_empty() and g_min >= _GobCfg.TROLL_ATTACK_ANIM_SEC * 0.9, "%.2f с" % g_min)
	var rl_ok: bool = not rest_len.is_empty()
	for rl in rest_len:
		if absf(float(rl) - _GobCfg.TROLL_REST_SEC) > 0.25:
			rl_ok = false
	verdict("A5 одышка %.2f с не перебивается: без удара/замаха, на месте; затем снова замах и удар" % _GobCfg.TROLL_REST_SEC,
		rl_ok and rest_bad == 0 and rest_move < 0.5 and after_rest_strike and (after_rest_wind or not cyc),
		"длины %s, внутри ударов/замахов %d, сдвиг %.2f м, после — замах %s, удар %s" % [
			str(rest_len.map(func(x): return snappedf(x, 0.01))), rest_bad, rest_move, str(after_rest_wind), str(after_rest_strike)])
	var asp := troll._active_sprite as AnimatedSprite3D
	var sf2: SpriteFrames = asp.sprite_frames if asp != null else null
	var in_set := sf2 != null
	if sf2 != null:
		for a2 in ["idle", "walk", "attack", "windup", "recovery", "death"]:
			if not sf2.has_animation(a2):
				in_set = false
	var played: bool = anims.has("attack") and anims.has("recovery") and (anims.has("windup") or not cyc)
	verdict("A6 ленты в деле: windup/attack/recovery поставлены, idle/walk/death в наборе", in_set and played,
		"в наборе %s, поставлены %s" % [str(in_set), str(anims.keys())])
	# ── B1 гибель на замахе ───────────────────────────────────────────────
	if cyc:
		var guard := 0
		while not troll.is_dead() and not troll.is_winding_up() and guard < int(hz * 8.0):
			await get_tree().physics_frame
			guard += 1
		var sw0: int = troll.strikes
		var was_w: bool = troll.is_winding_up()
		troll.take_damage(troll.current_health * 10.0 + 1.0e6, _alive(sp[1]))
		# Узел тролля освобождается вскоре после гибели — читаем, пока жив
		# (правило 5: сырая ссылка проверяется до доступа)
		var sw1: int = sw0
		var stale := false
		for _k in range(int(hz * 1.5)):
			if not is_instance_valid(troll):
				break
			sw1 = troll.strikes
			if troll.is_winded() or troll.is_winding_up():
				stale = true
			await get_tree().physics_frame
		verdict("B1 гибель на замахе — удара после смерти нет, одышка и замах сняты",
			was_w and sw1 == sw0 and not stale,
			"был на замахе %s, ударов после %d, висит одышка/замах %s" % [str(was_w), sw1 - sw0, str(stale)])
	# ── B2 туша с обломками дубины ────────────────────────────────────────
	var keep: bool = _Opt.troll_club_parts
	_Troll._corpse_cut.clear()
	_Opt.troll_club_parts = true
	var with_c: Array = _Troll.corpse_cut(false)
	_Troll._corpse_cut.clear()
	_Opt.troll_club_parts = false
	var bare: Array = _Troll.corpse_cut(false)
	_Troll._corpse_cut.clear()
	_Opt.troll_club_parts = keep
	var ok2: bool = not with_c.is_empty() and not bare.is_empty()
	var info := ""
	if ok2:
		for fi in [0, (with_c[0] as Array).size() - 1]:
			# Обломки лежат и поверх туши (кадр 0 — дубина ещё у тела): считаем
			# ИЗМЕНЁННЫЕ пиксели, а не прирост непрозрачных
			var dc: int = _diff((with_c[0] as Array)[fi], (bare[0] as Array)[fi])
			info += "кадр %d: изменено %d точек; " % [fi, dc]
			if dc < 200:
				ok2 = false
	verdict("B2 на туше обломки дубины (ClubPart1/2) — в первом и последнем кадре", ok2, info)
	_finish()

func _diff(a: Texture2D, b: Texture2D) -> int:
	var ia: Image = a.get_image()
	var ib: Image = b.get_image()
	var n := 0
	for y in range(0, mini(ia.get_height(), ib.get_height()), 2):
		for x in range(0, mini(ia.get_width(), ib.get_width()), 2):
			var ca := ia.get_pixel(x, y)
			var cb := ib.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) + absf(ca.a - cb.a) > 0.15:
				n += 1
	return n

func _opaque(t: Texture2D) -> int:
	var img: Image = t.get_image()
	var n := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			if img.get_pixel(x, y).a > 0.5:
				n += 1
	return n
