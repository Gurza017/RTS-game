extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: «В РАЗГАР БОЯ ПЕРЕСТАЮТ БИТЬ И ОТПЛЫВАЮТ» (ТЗ 14.11.2026, письмо 2, п. 2)
## ═══════════════════════════════════════════════════════════════════════════
## Правило владельца: «если враг в досягаемости — дерись и держи позицию».
##   A. 30 двуручников после «Яростной атаки» [R] против трёх отрядов
##      гоблинов-копейщиков по 50 (тяжёлая масса — снос включается)
##   B. 30 мечников (warrior) против той же толпы
##   C. 30 всадников с натиска (40 м разгона) в ту же толпу
## Мера: доля «стоящих у врага» — живой боец, у которого чужой в досягаемости
## (reach + 0.3) не меньше STALL_SEC подряд, а ударов (_strike_count) за эти
## STALL_SEC не было; сдвиг медианы отряда назад (прочь от толпы) за окно.
## Жизни ×LIFE — потерь нет, отплытие меряется в чистом виде.
## Запуск: godot --headless --path . res://qa_melee_stall/Test.tscn
##   -- [knob=melee_reach_fight:0] [only=A|B|C]

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const STALL_SEC := 3.0
const WINDOW_SEC := 24.0
const LIFE := 40.0
const ZONE_M := 4.0

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)
var _args: Dictionary = {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	var t := get_tree().create_timer(420.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 420 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_melee_stall: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, dir_x: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u.max_health *= LIFE
		u.current_health = u.max_health
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _alive(men: Array) -> Array:
	return men.filter(func(u): return is_instance_valid(u) and not (u as Unit).is_dead())

func _kill_all(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _median_x(men: Array) -> float:
	var xs: Array = []
	for u in _alive(men):
		xs.append((u as Unit).global_position.x)
	if xs.is_empty():
		return INF
	xs.sort()
	return float(xs[xs.size() / 2])

func _purge_wild(around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

## Сцена: kind (30) стоит на _site фронтом к +X; толпа 3 × 50 гоблинов в 8 м.
## cav — начать в 40 м (разгон). rage — [R] через 2 с после первого контакта
func _scene(kind: String, cav: bool, rage: bool) -> Dictionary:
	_purge_wild(_site, 110.0)
	await pframes(3)
	var start := _site + (Vector3(-40.0, 0.0, 0.0) if cav else Vector3.ZERO)
	var gap: float = 0.6 * Constants_spacing(kind)
	var r: Array = _squad(kind, P, start, 30, 10, gap, 1.0)
	var sid: int = r[0]
	var men: Array = r[1]
	var g_sids: Array = []
	var g_men: Array = []
	for k in range(3):
		var r2: Array = _squad("goblin_spearman", G, _site + Vector3(8.0 + float(k) * 4.0, 0.0,
			(float(k) - 1.0) * 3.0), 50, 10, 0.6, -1.0)
		g_sids.append(r2[0])
		g_men.append_array(r2[1])
	await pframes(5)
	for gs in g_sids:
		GameManager.squad_attack_squad(int(gs), sid, true)
	# Приказ игрока — ПКМ по толпе (одна цель на отряд, замок)
	var tgt: Unit = g_men[25]
	for m in men:
		(m as Unit).command_attack(tgt, true, true, true)
	# Ждём контакта (до 20 с)
	var t0: int = Unit.game_ms()
	var g := 0
	while Unit.game_ms() < t0 + 20000 and g < 4000:
		await pframes(5)
		g += 5
		if GameManager.squad_in_combat(sid) and GameManager._squad_pressed(sid):
			break
	await pframes(30)
	if rage:
		for m in _alive(men):
			if (m as Unit).has_method("start_rage_dash"):
				(m as Unit).call("start_rage_dash")
	await pframes(30)
	# Окно замера
	var x0: float = _median_x(men)
	var gx0: float = _median_x(g_men)
	var hits0: int = 0
	for m in _alive(men):
		hits0 += (m as Unit)._strike_count
	var last_hit: Dictionary = {}     # id → мс последнего удара
	var last_cnt: Dictionary = {}
	var reach_since: Dictionary = {}  # id → мс, с которого враг в досягаемости
	var samples := 0
	var in_reach_n := 0
	var stall_n := 0
	var hold_n := 0
	var zone_n := 0     # живых в 4 м от чужого (линия контакта и второй ряд)
	var frozen_n := 0   # из них стоят под удержанием сноса без ударов STALL_SEC
	var why: Dictionary = {}
	var drift_max := 0
	var tw: int = Unit.game_ms()
	g = 0
	while Unit.game_ms() < tw + int(WINDOW_SEC * 1000.0) and g < 8000:
		await pframes(10)
		g += 10
		var now: int = Unit.game_ms()
		drift_max = maxi(drift_max, GameManager.mass_drift_squads)
		for m in _alive(men):
			var u: Unit = m
			var id: int = u.get_instance_id()
			var c: int = u._strike_count
			if not last_cnt.has(id) or int(last_cnt[id]) != c:
				last_cnt[id] = c
				last_hit[id] = now
			var p: Vector3 = u.global_position
			if _foe_within(u, p, ZONE_M):
				zone_n += 1
				if now - u._mass_hold_seen_ms < 600 and now - int(last_hit[id]) >= int(STALL_SEC * 1000.0):
					frozen_n += 1
			var near: bool = _foe_within(u, p, u.reach() + 0.3)
			if not near:
				reach_since.erase(id)
				continue
			if not reach_since.has(id):
				reach_since[id] = now
			samples += 1
			if now - int(reach_since[id]) < int(STALL_SEC * 1000.0):
				continue
			in_reach_n += 1
			if u._mass_hold_until > now:
				hold_n += 1
			if now - int(last_hit[id]) >= int(STALL_SEC * 1000.0):
				stall_n += 1
				var tg = u.attack_target
				var td: float = -1.0
				if tg != null and is_instance_valid(tg):
					td = p.distance_to((tg as Node3D).global_position) - u.reach()
				var tag: String = "st%d%s%s%s%s%s%s%s%s%s" % [u.state,
					" core" if u._core_led() else "",
					" snz" if u._atk_snooze else "",
					" rear" if u._rear_press else "",
					" ap" if u._auto_pilot else "",
					(" hbAgo%d" % mini((now - u._mass_hold_seen_ms) / 500, 9)),
					" hold" if u._mass_hold_until > now else "",
					" spr" if u.sprinting else "",
					" chg" if u.is_charging else "",
					(" tgt+%.1f" % td) if td >= 0.0 else (" tgtIN" if tg != null and is_instance_valid(tg) else " noTgt")]
				# грубые корзины по расстоянию цели
				var key: String = tag.split(" tgt")[0] + (" tgt>0.5" if td > 0.5 else (" tgt≤0.5" if td >= 0.0 else (" tgtIN" if tg != null and is_instance_valid(tg) else " noTgt")))
				why[key] = int(why.get(key, 0)) + 1
	var x1: float = _median_x(men)
	var gx1: float = _median_x(g_men)
	var hits1: int = 0
	for m in _alive(men):
		hits1 += (m as Unit)._strike_count
	var out := {
		"stall": float(stall_n) / float(maxi(in_reach_n, 1)),
		"in_reach": in_reach_n,
		"frozen": float(frozen_n) / float(maxi(zone_n, 1)),
		"hold": float(hold_n) / float(maxi(in_reach_n, 1)),
		"back": x0 - x1,                  # + = отряд уехал назад (прочь от толпы, −X)
		"g_adv": gx0 - gx1,
		"hits": hits1 - hits0,
		"alive": _alive(men).size(),
		"drift": drift_max,
		"why": why,
	}
	print("  %s%s%s: стоят у врага без ударов %.0f %% (%d из %d бойцо-замеров в досягаемости ≥ %.0f с), под удержанием сноса %.0f %%" % [
		kind, " [R]" if rage else "", " с натиска" if cav else "", 100.0 * float(out["stall"]), stall_n, in_reach_n,
		STALL_SEC, 100.0 * float(out["hold"])])
	print("    сдвиг назад %.2f м, толпа вперёд %.2f м, ударов %d за %.0f с, живых %d, отрядов в сносе до %d" % [
		float(out["back"]), float(out["g_adv"]), int(out["hits"]), WINDOW_SEC, int(out["alive"]), drift_max])
	print("    у толпы (≤ %.0f м) замерли под сносом без ударов %.0f %% (%d из %d)" % [
		ZONE_M, 100.0 * float(out["frozen"]), frozen_n, zone_n])
	print("    разбор стоящих: %s" % str(why))
	print("    перехват под сносом: попыток %d, никого %d, взято %d" % [
		Unit.mass_retgt_try, Unit.mass_retgt_none, Unit.mass_retgt_set])
	Unit.mass_retgt_try = 0
	Unit.mass_retgt_none = 0
	Unit.mass_retgt_set = 0
	_kill_all(men)
	_kill_all(g_men)
	await pframes(10)
	return out

## Точная проверка: живой чужой не дальше r (EnemyNear ядра — грубая сетка,
## «может быть», и для меры не годится)
func _foe_within(u: Unit, p: Vector3, r: float) -> bool:
	for n in GameManager.unit_grid.query_radius(p, r):
		var v := n as Unit
		if v == null or v.is_dead() or v.faction == u.faction:
			continue
		if Vector2(v.global_position.x - p.x, v.global_position.z - p.z).length() <= r:
			return true
	return false

func Constants_spacing(kind: String) -> float:
	return float(preload("res://scripts/unit_stats_config.gd").formation_spacing_mult(kind))

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq"]:
		var nd = main.get(n)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	main._clear_area_of_resources(_site, 90.0)
	await pframes(3)
	print("  ручка melee_reach_fight = %s" % str(_Opt.melee_reach_fight))
	var only: String = String(_args.get("only", ""))
	if only == "" or only == "A":
		print("\n── A. 30 двуручников [R] против 150 гоблинов-копейщиков ──")
		var a: Dictionary = await _scene("swordsman", false, true)
		verdict("A1 двуручники у врага бьют (стоят без ударов ≤ 15 %)", float(a["stall"]) <= 0.15,
			"%.0f %%" % (100.0 * float(a["stall"])))
		verdict("A2 держат позицию (назад ≤ 2.5 м за %.0f с)" % WINDOW_SEC, float(a["back"]) <= 2.5,
			"%.2f м" % float(a["back"]))
		verdict("A3 у толпы не замирают под сносом (≤ 10 %)", float(a["frozen"]) <= 0.10,
			"%.0f %%" % (100.0 * float(a["frozen"])))
	if only == "" or only == "B":
		print("\n── B. 30 мечников против 150 гоблинов-копейщиков ──")
		var b: Dictionary = await _scene("warrior", false, false)
		verdict("B1 мечники у врага бьют (стоят без ударов ≤ 15 %)", float(b["stall"]) <= 0.15,
			"%.0f %%" % (100.0 * float(b["stall"])))
		# Снос лёгкой стороны массой — заказ 10.11 (Mass-Push), не регрессия:
		# сдвиг назад здесь печатается, а судится только «замерли без ударов»
		print("  B: сдвиг назад %.2f м (снос массой по заказу Mass-Push — справочно)" % float(b["back"]))
		verdict("B2 у толпы не замирают под сносом (≤ 10 %)", float(b["frozen"]) <= 0.10,
			"%.0f %%" % (100.0 * float(b["frozen"])))
	if only == "" or only == "C":
		print("\n── C. 30 всадников с натиска в 150 гоблинов-копейщиков ──")
		var c: Dictionary = await _scene("horseman", true, false)
		verdict("C1 всадники у врага бьют (стоят без ударов ≤ 15 %)", float(c["stall"]) <= 0.15,
			"%.0f %%" % (100.0 * float(c["stall"])))
		verdict("C2 держат позицию (назад ≤ 2.5 м)", float(c["back"]) <= 2.5, "%.2f м" % float(c["back"]))
	_finish()
