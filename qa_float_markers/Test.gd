extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ВСПЛЫВАЮЩИЕ МАРКЕРЫ НАД ОТРЯДАМИ (ТЗ 03.11.2026, третье письмо)
## ═══════════════════════════════════════════════════════════════════════════
##   A  пул: узлов ровно POOL_SIZE, 200 маркеров подряд узлов не добавляют,
##      живых не больше пула, лишние забирают старейший слот;
##   B  жизнь и движение: маркер отряда жив до SQUAD_LIFE и снят после, подъём
##      не больше SQUAD_RISE; золото пня живёт LAIR_REWARD_SEC (3 с);
##   C  слияние: тот же род рядом — второй значок не заводится;
##   D  ранг отряда в режиме — значок знамени, «+XP Level», «дзынь»;
##   E  приказ 30 отрядам тремя кучами — три иконки и звук меча; щит от [S];
##   F  тумблер выключен — ранг и приказ маркеров не дают.
## Тумблер ставится полем game_settings (без записи файла настроек).
## Запуск: godot --headless --path . res://qa_float_markers/Test.tscn

const _GS := preload("res://scripts/game_settings.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
const _FM := preload("res://scripts/fx/FloatMarkers.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _was: bool = false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 240 с")
			_finish())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

## Ждать реальные секунды кадрами отрисовки (маркеры живут в _process)
func wait_sec(sec: float) -> void:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(sec * 1000.0):
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	_GS._float_markers = _was
	print("\n═════ ИТОГ qa_float_markers: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)

## Точка земли под центром экрана
func _focus() -> Vector3:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var vs: Vector2 = get_viewport().get_visible_rect().size * 0.5
	var o: Vector3 = cam.project_ray_origin(vs)
	var d: Vector3 = cam.project_ray_normal(vs)
	var t: float = -o.y / d.y if absf(d.y) > 0.001 else 20.0
	var p: Vector3 = o + d * t
	return Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)

func _mk_squad(fac: int, at: Vector3, n: int) -> int:
	var sid: int = GameManager.new_squad(fac, "spearman")
	for i in range(n):
		var u: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i % 3) * 0.8, 0.0, float(i / 3) * 0.8)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

func _run() -> void:
	_GS.load_view_settings()
	_was = _GS._float_markers
	_GS._float_markers = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(2)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	var cam = main.get("_camera")
	if cam != null:
		cam.set_process(false)
	await pframes(4)
	var fm = GameManager.float_markers()
	verdict("A0 пул заведён", fm != null)
	if fm == null:
		_finish()
		return
	var f: Vector3 = _focus()

	print("\n═════ A. ПУЛ ═════")
	var n0: int = fm.pool_nodes()
	verdict("A1 узлов ровно POOL_SIZE", n0 == _FM.POOL_SIZE, "узлов %d" % n0)
	var tex: Texture2D = load(fm.ICON_DIR + "sword.png")
	for i in range(200):
		# Разные места и роды (слияние не мешает), все в кадре — у фокуса
		var p := f + Vector3(float(i % 20) * 0.5 - 5.0, 3.0, float(i / 20) * 0.5 - 2.5)
		fm.spawn(p, tex, "", Color.WHITE, 1.5, 0.45, 1.3, 100 + i)
	verdict("A2 200 маркеров узлов не добавили", fm.pool_nodes() == n0, "узлов %d" % fm.pool_nodes())
	verdict("A3 живых не больше пула", fm.active_count() <= _FM.POOL_SIZE, "живых %d" % fm.active_count())
	verdict("A4 лишние забрали старейший слот", int(fm.recycled) >= 200 - _FM.POOL_SIZE,
		"переиспользований %d" % int(fm.recycled))
	await wait_sec(1.8)
	verdict("A5 пул опустел и _process снят", fm.active_count() == 0 and not fm.is_processing())

	print("\n═════ B. ЖИЗНЬ И ДВИЖЕНИЕ ═════")
	var base := f + Vector3(0.0, 3.0, 0.0)
	fm.spawn(base, tex, "", Color.WHITE, _FM.SQUAD_LIFE, _FM.SQUAD_RISE, 1.3, 50)
	var sl = fm._active[0]
	await wait_sec(_FM.SQUAD_LIFE * 0.7)
	var dy: float = (sl.root as Node3D).position.y - base.y
	verdict("B1 через 0.7 жизни маркер жив", fm.active_count() == 1)
	verdict("B2 подъём мал (0 < dy ≤ SQUAD_RISE)", dy > 0.0 and dy <= _FM.SQUAD_RISE + 0.001, "dy %.3f м" % dy)
	verdict("B3 угасает (альфа < 1)", (sl.icon as Sprite3D).modulate.a < 0.99,
		"альфа %.2f" % (sl.icon as Sprite3D).modulate.a)
	await wait_sec(_FM.SQUAD_LIFE * 0.5)
	verdict("B4 после жизни снят", fm.active_count() == 0)
	verdict("B5 золото пня живёт 3 с", is_equal_approx(_Spawn.LAIR_REWARD_SEC, 3.0))
	fm.spawn(base, tex, "+5000", Color.GOLD, _Spawn.LAIR_REWARD_SEC, _Spawn.LAIR_REWARD_RISE, 2.2, fm.KIND_GOLD)
	await wait_sec(2.5)
	verdict("B6 золото живо на 2.5 с", fm.active_count() == 1)
	await wait_sec(0.8)
	verdict("B7 золото снято после 3 с", fm.active_count() == 0)

	print("\n═════ C. СЛИЯНИЕ ═════")
	var m0: int = int(fm.merged)
	fm.spawn(base, tex, "", Color.WHITE, 1.5, 0.45, 1.3, fm.KIND_SWORD)
	var ok2: bool = fm.spawn(base + Vector3(2.0, 0.0, 0.0), tex, "", Color.WHITE, 1.5, 0.45, 1.3, fm.KIND_SWORD)
	verdict("C1 тот же род в 2 м — второй значок не заведён",
		not ok2 and fm.active_count() == 1 and int(fm.merged) == m0 + 1)
	await wait_sec(1.7)

	print("\n═════ D. РАНГ ОТРЯДА ═════")
	var sid: int = _mk_squad(Constants.FACTION_PLAYER, f + Vector3(-3.0, 0.0, 0.0), 6)
	await pframes(4)
	var need := 1
	while _UCfg.veteran_level_for_kills("spearman", need) < 1 and need < 5000:
		need += 1
	AudioManager.ui_last = ""
	var g0: int = int(GameManager.vet_auto_grants)
	GameManager.credit_kills(sid, need)
	await frames(2)
	var xp_ok := false
	var tex_ok := false
	for a in fm._active:
		if int(a.kind) == int(fm.KIND_XP):
			# ТЗ 05.11.2026: слово «Level» снято, уровень читается по знамени
			xp_ok = String((a.label as Label3D).text) == _FM.XP_TEXT
			tex_ok = (a.icon as Sprite3D).texture != null
	verdict("D1 ранг поднят (%d убийств)" % need, int(GameManager.vet_auto_grants) > g0)
	verdict("D2 над отрядом «+XP»", xp_ok)
	verdict("D3 значок — знамя новой ступени", tex_ok)
	verdict("D4 звук «дзынь» выдачи знамени (тихий marker_xp, ТЗ 03.11 пятое письмо)", AudioManager.ui_last == "marker_xp",
		"ui_last=%s" % AudioManager.ui_last)
	await wait_sec(1.7)

	print("\n═════ E. ПРИКАЗ МНОГИМ ОТРЯДАМ ═════")
	var sids: Array = []
	for k in range(30):
		var cl: int = k % 3
		var at := f + Vector3(float(cl) * 9.0 - 9.0 + float(k / 3 % 3) * 0.6, 0.0, float(k / 9) * 0.6)
		sids.append(_mk_squad(Constants.FACTION_PLAYER, at, 2))
	await pframes(6)
	var s0: int = int(fm.spawned)
	for k2 in [0, 1, 2]:
		var sp: Vector3 = fm.squad_point(int(sids[k2]))
		print("    отряд %d: точка %s, в кадре %s" % [k2, str(sp), str(fm._in_view(sp)) if sp.is_finite() else "-"])
	AudioManager.ui_last = ""
	fm.squads_order(sids, fm.KIND_SWORD)
	await frames(1)
	var shown: int = int(fm.spawned) - s0
	verdict("E1 30 отрядов тремя кучами — три иконки", shown == 3, "иконок %d" % shown)
	verdict("E2 звук значка", AudioManager.ui_last == "marker_pop", "ui_last=%s" % AudioManager.ui_last)
	await wait_sec(1.7)
	var sm = main.selection_manager
	var men: Array = []
	for m in GameManager.squads[sids[0]]["members"]:
		men.append(m)
	sm.select_units(men)
	await frames(2)
	AudioManager.ui_last = ""
	var s1: int = int(fm.spawned)
	sm._order_marker(false)
	await frames(1)
	verdict("E3 [S] — щит над выделенным",
		int(fm.spawned) == s1 + 1 and AudioManager.ui_last == "marker_pop",
		"значков +%d, ui_last=%s" % [int(fm.spawned) - s1, AudioManager.ui_last])
	await wait_sec(1.7)

	print("\n═════ G. ЗНАЧОК ЕДЕТ ВМЕСТЕ С ОТРЯДОМ (ТЗ 20.11.2026) ═════")
	# Идущий отряд, значок приказа над ним: смещение значка от средней
	# НАРИСОВАННОЙ точки отряда в каждом кадре отрисовки должно быть
	# постоянным — без «догонялок» (отставания) и рывков
	var gsid: int = _mk_squad(Constants.FACTION_PLAYER, f + Vector3(-6.0, 0.0, -1.0), 9)
	await pframes(6)
	for gk in range(20):
		await get_tree().process_frame
	print("    G: точка %s, в кадре %s" % [str(fm.squad_point(gsid)), str(fm._in_view(fm.squad_point(gsid))) if fm.squad_point(gsid).is_finite() else "-"])
	fm.squads_order([gsid], fm.KIND_SWORD)
	var gslot = null
	for a in fm._active:
		if int(a.sid) == gsid:
			gslot = a
	verdict("G0 значок над отрядом заведён", gslot != null)
	if gslot != null:
		var gm: Array = []
		for m in GameManager.squads[gsid]["members"]:
			gm.append(m)
		for m in gm:
			(m as Unit).command_move((m as Unit).global_position + Vector3(14.0, 0.0, 0.0))
		var offs: Array = []
		var lag_max := 0.0
		var jerk_max := 0.0
		var prev_off := Vector3.INF
		var moved0: Vector3 = Vector3.ZERO
		var fcount := 0
		while fcount < 110 and fm.active_count() > 0 and bool(gslot.active):
			await get_tree().process_frame
			fcount += 1
			var acc := Vector3.ZERO
			for m in gm:
				acc += (m as Unit).draw_position()
			acc /= float(gm.size())
			if fcount == 1:
				moved0 = acc
			var mp: Vector3 = (gslot.root as Node3D).position
			var off := Vector3(mp.x - acc.x, 0.0, mp.z - acc.z)
			if prev_off.is_finite():
				jerk_max = maxf(jerk_max, off.distance_to(prev_off))
			prev_off = off
			offs.append(off)
		var mean := Vector3.ZERO
		for o in offs:
			mean += o
		mean /= float(maxi(1, offs.size()))
		for o in offs:
			lag_max = maxf(lag_max, (o as Vector3).distance_to(mean))
		var travel: float = Vector2(prev_off.x, prev_off.z).length() if false else 0.0
		var acc2 := Vector3.ZERO
		for m in gm:
			acc2 += (m as Unit).draw_position()
		acc2 /= float(gm.size())
		travel = Vector2(acc2.x - moved0.x, acc2.z - moved0.z).length()
		verdict("G1 отряд прошёл заметный путь", travel > 1.5, "%.2f м за %d кадров" % [travel, fcount])
		var follow_on: bool = preload("res://scripts/perf_config.gd").marker_follow_draw
		if follow_on:
			verdict("G2 смещение значка от отряда постоянно (≤ 0.15 м)", lag_max <= 0.15,
				"разброс %.3f м" % lag_max)
			verdict("G3 нет рывков кадр к кадру (≤ 0.05 м)", jerk_max <= 0.05, "рывок %.3f м" % jerk_max)
		else:
			print("    пружина: разброс %.3f м, рывок %.3f м" % [lag_max, jerk_max])
	await wait_sec(2.5)

	print("\n═════ F. ТУМБЛЕР ВЫКЛЮЧЕН ═════")
	_GS._float_markers = false
	var s2: int = int(fm.spawned)
	var sid2: int = _mk_squad(Constants.FACTION_PLAYER, f + Vector3(4.0, 0.0, 4.0), 4)
	await pframes(4)
	GameManager.credit_kills(sid2, need)
	fm.squads_order(sids, fm.KIND_SWORD)
	sm._order_marker(true)
	await frames(2)
	verdict("F1 выключено — ни одного маркера", int(fm.spawned) == s2,
		"значков +%d" % (int(fm.spawned) - s2))
	_finish()
