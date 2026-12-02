extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_catapult_stone — ЦИКЛ ЯДРА КАТАПУЛЬТЫ (01.12.2026, ручка
## perf_config.catapult_stone_v2; теги Stone Projectile.aseprite)
##   A1 выстрел озвучен ОДИН раз в миг вылета (после паузы броска), свистом
##      как у баллисты (catapult_whoosh), из точки броска
##   A2 полёт — лента Stone_Spinning: кадры 0..3 сменяются (10 к/с)
##   A3 урон и взрыв в ОДНОМ физкадре: жертва ранена в кадре падения, взрыв
##      поставлен там же
##   A4 взрыв — лист Stone Projectile: все 6 кадров, каждый ≥ 0.08 с, последний
##      тоже; узел освобождён после ленты (≤ 0.2 с хвоста), не висит
##   A5 низ взрыва на грунте (центр кадра поднят на низ рисунка)
##   A6 ядро разбитой до броска катапульты не вылетает, звука нет
##   A7 чужое ядро в тумане не видно
## Запуск: <godot> --headless --path . res://qa_catapult_stone/Test.tscn -- nowait=1
const _Stone := preload("res://scripts/units/CatapultStone.gd")
const _Opt := preload("res://scripts/perf_config.gd")
var main = null
var _pass := 0
var _fail := 0
var _log: Array = []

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
	print("\n═════ ИТОГ qa_catapult_stone: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("  СТОРОЖ: таймаут")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = (Building.PRELOAD_SCENES[kind] as PackedScene).instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _stone(shooter, from: Vector3, to: Vector3, fac: int, delay: float) -> Node3D:
	var s = _Stone.new()
	s.dmg = 30.0
	s.splash_r = 3.2
	s.fac = fac
	s.shooter = shooter
	s.delay = delay
	s.launch(from, to, 15.0, 0.45)
	main.world_root().add_child(s)
	return s

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(10)
	if main.enemy_ai != null: main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null: main.goblin_ai.set_process(false)
	for n in get_tree().get_nodes_in_group("all_units"):
		(n as Unit).set_tick(false)
	var fog_keep: bool = GameManager.fog.enabled if GameManager.fog != null else false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	var v2: bool = _Opt.catapult_stone_v2
	var hz: float = float(Engine.physics_ticks_per_second)
	var base: Vector3 = main.PLAYER_BASE_ANCHOR + Vector3(30.0, 0.0, 30.0)
	main._clear_area_of_resources(base, 40.0)
	var shooter: Unit = _spawn("spearman", Constants.FACTION_PLAYER, base)
	shooter.set_tick(false)
	var tgt_at: Vector3 = base + Vector3(20.0, 0.0, 0.0)
	tgt_at.y = GameManager.get_terrain_height(tgt_at.x, tgt_at.z)
	var foe: Unit = _spawn("spearman", Constants.FACTION_ENEMY, tgt_at)
	foe.set_tick(false)
	foe.max_health = 1e6
	foe.current_health = 1e6
	foe._soa_push_stats()
	AudioManager.sfx_trace = true
	AudioManager.sfx_play_trace.clear()
	var from: Vector3 = base + Vector3(0.0, 1.8, 0.0)
	var s := _stone(shooter, from, foe.global_position, Constants.FACTION_PLAYER, 0.45)
	var cat: String = "catapult_whoosh" if v2 else "catapult_shot"
	var shot_f := -1
	var vis_f := -1
	var f := 0
	var regions: Dictionary = {}
	var hp0: float = foe.current_health
	var hurt_f := -1
	var land_f := -1
	var imp0: int = _Stone.impacts_shown
	var land0: int = _Stone.landed_total
	var fx = null                     # сырая ссылка: освобождённый == null
	var fx_f0 := -1
	var fr_first: Dictionary = {}
	var fx_gone_f := -1
	while f < int(hz * 6.0):
		await get_tree().physics_frame
		f += 1
		for e in AudioManager.sfx_play_trace:
			if String(e[0]) == cat and shot_f < 0:
				shot_f = f
		if is_instance_valid(s):
			if s.visible and vis_f < 0:
				vis_f = f
			var spr = s.get("_spr")
			if spr != null and is_instance_valid(spr) and s.visible:
				regions[int((spr as Sprite3D).region_rect.position.x / 128.0)] = true
		if hurt_f < 0 and foe.current_health < hp0:
			hurt_f = f
		if land_f < 0 and _Stone.landed_total > land0:
			land_f = f
			# Взрыв — узел в группе обломков (Sprite3D с листом взрыва)
			for d in get_tree().get_nodes_in_group("catapult_debris"):
				if d is Sprite3D and (d as Sprite3D).hframes == _Stone.IMPACT_FRAMES and (d as Sprite3D).visible:
					fx = d
			fx_f0 = f if fx != null else -1
		if fx_f0 >= 0 and fx_gone_f < 0:
			if is_instance_valid(fx) and not fx.is_queued_for_deletion():
				var fr: int = fx.frame
				if not fr_first.has(fr):
					fr_first[fr] = f
			elif fx_gone_f < 0:
				fx_gone_f = f
				break
	var shots: int = 0
	for e in AudioManager.sfx_play_trace:
		if String(e[0]) == cat:
			shots += 1
	verdict("A1 выстрел озвучен один раз в миг вылета (%s)" % cat,
		shots == 1 and shot_f >= 0 and absf(float(shot_f - vis_f)) <= 1.0 and shot_f >= int(0.45 * hz) - 1,
		"звуков %d, кадр звука %d, кадр вылета %d" % [shots, shot_f, vis_f])
	verdict("A2 полёт — лента Stone_Spinning, кадры сменяются", regions.size() >= 3, "кадров ленты %s" % str(regions.keys()))
	verdict("A3 урон и взрыв в одном физкадре", hurt_f >= 0 and hurt_f == land_f and _Stone.impacts_shown > imp0,
		"ранен в %d, падение в %d, взрывов +%d" % [hurt_f, land_f, _Stone.impacts_shown - imp0])
	var durs: Array = []
	var keys: Array = fr_first.keys()
	keys.sort()
	for i in range(keys.size()):
		var nxt: int = int(fr_first[keys[i + 1]]) if i + 1 < keys.size() else fx_gone_f
		durs.append(float(nxt - int(fr_first[keys[i]])) / hz)
	var dmin := 99.0
	for d2 in durs:
		dmin = minf(dmin, float(d2))
	var total: float = float(fx_gone_f - fx_f0) / hz if fx_gone_f > 0 else -1.0
	if v2:
		verdict("A4 взрыв: все 6 кадров по ≥ 0.08 с (и последний), затем узел освобождён",
			keys.size() == _Stone.IMPACT_FRAMES and dmin >= 0.08 and total > 0.0 and total <= 0.6 + 0.2,
			"кадры %s, длительности %s, всего %.2f с" % [str(keys), str(durs.map(func(x): return snappedf(x, 0.01))), total])
		var gy: float = GameManager.get_terrain_height(tgt_at.x, tgt_at.z)
		var lift: float = _Stone._impact_lift()
		verdict("A5 низ рисунка взрыва на грунте", absf(lift - 1.23) < 0.2 and lift > 0.55,
			"центр кадра над грунтом %.2f м (низ рисунка 205 из 256 px)" % lift)
	else:
		verdict("A4 (ручка выкл) прежний взрыв", keys.size() >= 1, "кадры %s, всего %.2f с" % [str(keys), total])
	# ── A6 катапульта пала до вылета ─────────────────────────────────────
	var sh2: Unit = _spawn("spearman", Constants.FACTION_PLAYER, base + Vector3(0.0, 0.0, 6.0))
	sh2.set_tick(false)
	AudioManager.sfx_play_trace.clear()
	var c0: int = _Stone.cancelled_total
	var l0: int = _Stone.landed_total
	var s2 := _stone(sh2, from, foe.global_position, Constants.FACTION_PLAYER, 0.45)
	await pframes(3)
	sh2.take_damage(1e9, null)
	await pframes(int(hz * 2.5))
	var sh_n := 0
	for e in AudioManager.sfx_play_trace:
		if String(e[0]) == cat:
			sh_n += 1
	if v2:
		verdict("A6 ядро разбитой до броска катапульты не вылетает и не звучит",
			not is_instance_valid(s2) and _Stone.cancelled_total == c0 + 1 and _Stone.landed_total == l0 and sh_n == 0,
			"снято %d, упало %d, звуков %d" % [_Stone.cancelled_total - c0, _Stone.landed_total - l0, sh_n])
	# ── A7 чужое ядро в тумане ───────────────────────────────────────────
	if v2 and GameManager.fog != null:
		GameManager.fog.enabled = true
		await pframes(4)
		# Точка заведомо в тумане: дальний угол карты от базы игрока
		var far: Vector3 = Vector3(-main.PLAYER_BASE_ANCHOR.x, 0.0, -main.PLAYER_BASE_ANCHOR.z)
		var dark := Vector3.INF
		for k in range(40):
			var p := far + Vector3(float(k) * 7.0 - 140.0, 0.0, float(k % 5) * 9.0)
			if not GameManager.fog.is_lit(p.x, p.z):
				dark = p
				break
		if dark.is_finite():
			var sh3: Unit = _spawn("spearman", Constants.FACTION_ENEMY, dark)
			sh3.set_tick(false)
			var s3 := _stone(sh3, dark + Vector3(0.0, 1.8, 0.0), dark + Vector3(12.0, 0.0, 0.0), Constants.FACTION_ENEMY, 0.0)
			var seen := false
			for _i in range(int(hz * 0.6)):
				await get_tree().physics_frame
				if is_instance_valid(s3) and s3.visible:
					seen = true
			verdict("A7 чужое ядро в тумане не видно", not seen, "показано=%s" % str(seen))
		else:
			verdict("A7 чужое ядро в тумане не видно", false, "тёмной точки не нашлось")
		GameManager.fog.enabled = fog_keep
	_finish()
