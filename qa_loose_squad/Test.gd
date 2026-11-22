extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: «РЫХЛЫЙ ОТРЯД ПОД НАПОРОМ ЦЕЛИКОМ ОТПЛЫВАЕТ» (ТЗ 14.11.2026, третье
## письмо, узел 1)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: мечники после боя распылены по глубине (кто впереди, кто сзади),
## на них давит более массивный красный строй — и ВЕСЬ отряд, включая тыл без
## контакта, «плывёт» назад и не бьёт. Желаемое — гармошка: передние пятятся
## и вминаются в задних, тыл без контакта не сносится, а подтягивается к
## фронту, строй уплотняется, каждый в досягаемости бьёт.
##   A. 30 мечников (warrior) с ПКМ по красным, разброс 6-15 м по глубине
##   B. 30 мечников без приказа (после боя, сами отвечают), тот же разброс
##   C. 30 двуручников с ПКМ, тот же разброс
## Напор: 3 красных отряда мечников по 30 (перевес 3:1 — снос на полной
## скорости). Жизни ×LIFE — потерь нет, меряется поведение.
## Меры за окно WINDOW_SEC:
##   • тыл (дальше REAR_M от чужого в начале окна): доля уехавших ПРОЧЬ от
##     врага больше чем на AWAY_M, и средний сдвиг к врагу;
##   • «замерли»: живой с чужим ≤ ZONE_M и без удара STALL_SEC подряд;
##   • «тупят»: без удара STALL_SEC, чужой дальше досягаемости, к врагу за
##     1 с не приблизился, и цели нет или она за досягаемостью;
##   • разлёт отряда (80-й перцентиль расстояния до медианы) в начале и в конце;
##   • удары за окно.
## Запуск: godot --headless --path . res://qa_loose_squad/Test.tscn
##   -- [knob=mass_front_only:0] [only=A|B|C]

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY
const STALL_SEC := 3.0
const WINDOW_SEC := 20.0
const LIFE := 40.0
const ZONE_M := 4.0
const REAR_M := 4.0
const AWAY_M := 1.0

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _site: Vector3 = Vector3(120.0, 0.0, 60.0)
var _args: Dictionary = {}
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	var t := get_tree().create_timer(400.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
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
	print("\n═════ ИТОГ qa_loose_squad: прошло %d, провалов: %d ═════" % [_pass, _fail])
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

func _squad_at(kind: String, fac: int, pts: Array) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for p in pts:
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u.max_health *= LIFE
		u.current_health = u.max_health
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

func _grid(at: Vector3, n: int, cols: int, gap: float, dir_x: float) -> Array:
	var pts: Array = []
	for i in range(n):
		pts.append(at + Vector3(-dir_x * float(i / cols) * gap, 0.0,
			(float(i % cols) - float(cols - 1) * 0.5) * gap))
	return pts

func _alive(men: Array) -> Array:
	return men.filter(func(u): return is_instance_valid(u) and not (u as Unit).is_dead())

func _kill_all(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

func _purge_wild(around: Vector3, r: float) -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		var u := n as Unit
		if u == null or u.is_dead():
			continue
		if Vector2(u.global_position.x - around.x, u.global_position.z - around.z).length() < r:
			u.take_damage(1e12)

## Расстояние до ближайшего живого чужого (точно, по сетке узлов); INF — нет в r
func _foe_dist(u: Unit, p: Vector3, r: float) -> float:
	var best: float = INF
	for n in GameManager.unit_grid.query_radius(p, r):
		var v := n as Unit
		if v == null or v.is_dead() or v.faction == u.faction:
			continue
		var d: float = Vector2(v.global_position.x - p.x, v.global_position.z - p.z).length()
		if d < best:
			best = d
	return best

## 80-й перцентиль расстояния до медианы отряда (м)
func _spread(men: Array) -> float:
	var al: Array = _alive(men)
	if al.is_empty():
		return 0.0
	var xs: Array = []
	var zs: Array = []
	for u in al:
		xs.append((u as Unit).global_position.x)
		zs.append((u as Unit).global_position.z)
	xs.sort(); zs.sort()
	var mx: float = xs[xs.size() / 2]
	var mz: float = zs[zs.size() / 2]
	var ds: Array = []
	for u in al:
		var p: Vector3 = (u as Unit).global_position
		ds.append(Vector2(p.x - mx, p.z - mz).length())
	ds.sort()
	return float(ds[mini(ds.size() - 1, int(float(ds.size()) * 0.8))])

## Сцена: отряд kind разбросан по глубине 6-15 м (фронт у x=_site.x, тыл к −X),
## красные — три отряда мечников по 30 в 2 м перед фронтом, давят к −X
func _scene(kind: String, order: bool) -> Dictionary:
	_purge_wild(_site, 110.0)
	await pframes(3)
	_rng.seed = 1411
	var pts: Array = []
	for i in range(30):
		# Глубина: треть у фронта (0-2 м), остальные 6-15 м сзади; ширина ±7 м
		var depth: float = _rng.randf_range(0.0, 2.0) if i < 10 else _rng.randf_range(6.0, 15.0)
		pts.append(_site + Vector3(-depth, 0.0, _rng.randf_range(-7.0, 7.0)))
	var r: Array = _squad_at(kind, P, pts)
	var sid: int = r[0]
	var men: Array = r[1]
	var r_sids: Array = []
	var r_men: Array = []
	for k in range(3):
		var r2: Array = _squad_at("warrior", R, _grid(_site + Vector3(2.5 + float(k) * 2.5, 0.0,
			(float(k) - 1.0) * 5.0), 30, 10, 0.6, -1.0))
		r_sids.append(r2[0])
		r_men.append_array(r2[1])
	await pframes(5)
	for rs in r_sids:
		GameManager.squad_attack_squad(int(rs), sid, true)
	if order:
		GameManager.squad_attack_squad(sid, int(r_sids[1]), true)
	# Контакт и включение сноса — до 10 с
	var t0: int = Unit.game_ms()
	var g := 0
	var drifted := false
	while Unit.game_ms() < t0 + 10000 and g < 3000:
		await pframes(5)
		g += 5
		if GameManager._mass_drift.has(sid):
			drifted = true
			break
	await pframes(20)
	# Тыл на начало окна
	var rear: Dictionary = {}   # id → x в начале
	for m in _alive(men):
		var u: Unit = m
		if _foe_dist(u, u.global_position, REAR_M) > REAR_M:
			rear[u.get_instance_id()] = u.global_position.x
	var sp0: float = _spread(men)
	var hits0: int = 0
	for m in _alive(men):
		hits0 += (m as Unit)._strike_count
	var last_hit: Dictionary = {}
	var last_cnt: Dictionary = {}
	var prev_d: Dictionary = {}     # id → [мс, дистанция до чужого]
	var zone_n := 0
	var frozen_n := 0
	var dull_n := 0
	var all_n := 0
	var held_rear := 0
	var rear_samples := 0
	var why: Dictionary = {}
	var tw: int = Unit.game_ms()
	g = 0
	while Unit.game_ms() < tw + int(WINDOW_SEC * 1000.0) and g < 8000:
		await pframes(10)
		g += 10
		var now: int = Unit.game_ms()
		for m in _alive(men):
			var u: Unit = m
			var id: int = u.get_instance_id()
			var c: int = u._strike_count
			if not last_cnt.has(id) or int(last_cnt[id]) != c:
				last_cnt[id] = c
				last_hit[id] = now
			var p: Vector3 = u.global_position
			var fd: float = _foe_dist(u, p, 16.0)
			all_n += 1
			var quiet: bool = now - int(last_hit[id]) >= int(STALL_SEC * 1000.0)
			if fd <= ZONE_M:
				zone_n += 1
				if quiet and fd <= u.reach() + 0.3:
					frozen_n += 1
			elif fd < INF:
				rear_samples += 1
				if u._mass_hold_until > now:
					held_rear += 1
			# «Тупит»: тих, враг вне досягаемости, к нему не приблизился за 1 с
			var pd: Variant = prev_d.get(id)
			if pd == null or now - int((pd as Array)[0]) >= 1000:
				var closing: bool = pd != null and fd < float((pd as Array)[1]) - 0.1
				if pd != null and quiet and fd > u.reach() + 0.3 and fd < INF and not closing:
					dull_n += 1
					var tg = u.attack_target
					var tag: String = "st%d%s%s%s" % [u.state,
						" hold" if u._mass_hold_until > now else "",
						" core" if u._core_led() else "",
						" noTgt" if tg == null or not is_instance_valid(tg) else ""]
					why[tag] = int(why.get(tag, 0)) + 1
				prev_d[id] = [now, fd]
	var sp1: float = _spread(men)
	var hits1: int = 0
	for m in _alive(men):
		hits1 += (m as Unit)._strike_count
	var away := 0
	var adv_sum := 0.0
	var rear_n := 0
	for m in _alive(men):
		var u: Unit = m
		var id: int = u.get_instance_id()
		if not rear.has(id):
			continue
		rear_n += 1
		var dx: float = u.global_position.x - float(rear[id])   # + = к врагу
		adv_sum += dx
		if dx < -AWAY_M:
			away += 1
	var out := {
		"drifted": drifted,
		"rear_n": rear_n,
		"rear_away": float(away) / float(maxi(rear_n, 1)),
		"rear_adv": adv_sum / float(maxi(rear_n, 1)),
		"rear_held": float(held_rear) / float(maxi(rear_samples, 1)),
		"frozen": float(frozen_n) / float(maxi(zone_n, 1)),
		"dull": float(dull_n) / float(maxi(all_n / 10, 1)),
		"sp0": sp0, "sp1": sp1,
		"hits": hits1 - hits0,
	}
	print("  %s%s: снос включился=%s, тыловых %d — уехали прочь от врага %.0f %%, средний сдвиг к врагу %+.2f м, под удержанием сноса %.0f %% замеров тыла" % [
		kind, " (ПКМ)" if order else " (без приказа)", str(drifted), rear_n,
		100.0 * float(out["rear_away"]), float(out["rear_adv"]), 100.0 * float(out["rear_held"])])
	print("    в досягаемости без удара %d с: %.0f %%; «тупят» вне досягаемости: %.0f %% секундных замеров; разлёт %.1f → %.1f м; ударов %d за %.0f с" % [
		int(STALL_SEC), 100.0 * float(out["frozen"]), 100.0 * float(out["dull"]), sp0, sp1, int(out["hits"]), WINDOW_SEC])
	print("    разбор «тупят»: %s" % str(why))
	_kill_all(men)
	_kill_all(r_men)
	await pframes(10)
	return out

func _judge(tag: String, o: Dictionary) -> void:
	verdict("%s1 снос включился (сцена воспроизведена)" % tag, bool(o["drifted"]))
	# Тыловой, дошедший до фронта, дальше пятится вместе с фронтом — это
	# гармошка, а не отплытие; судится признак: без контакта (чужой дальше
	# ZONE_M) боец не под удержанием сноса. Доля «уехали прочь» — справочно
	verdict("%s2 тыл без контакта не сносится и не держит место (≤ 5 %% замеров)" % tag,
		float(o["rear_held"]) <= 0.05, "%.0f %% замеров; уехали прочь > %.0f м — %.0f %% из %d (справочно)" % [
			100.0 * float(o["rear_held"]), AWAY_M, 100.0 * float(o["rear_away"]), int(o["rear_n"])])
	verdict("%s3 тыл подтягивается к фронту (средний сдвиг к врагу > 0)" % tag,
		float(o["rear_adv"]) > 0.0, "%+.2f м" % float(o["rear_adv"]))
	verdict("%s4 строй уплотняется (разлёт в конце ≤ в начале)" % tag,
		float(o["sp1"]) <= float(o["sp0"]) + 0.3, "%.1f → %.1f м" % [float(o["sp0"]), float(o["sp1"])])
	verdict("%s5 в досягаемости бьют (без удара %d с ≤ 10 %%)" % [tag, int(STALL_SEC)],
		float(o["frozen"]) <= 0.10, "%.0f %%" % (100.0 * float(o["frozen"])))
	verdict("%s6 вне досягаемости не тупят (тих %d с и не сближается ≤ 15 %% замеров)" % [tag, int(STALL_SEC)],
		float(o["dull"]) <= 0.15, "%.0f %%" % (100.0 * float(o["dull"])))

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
	print("  ручка mass_front_only = %s" % str(_Opt.mass_front_only))
	var only: String = String(_args.get("only", ""))
	if only == "" or only == "A":
		print("\n── A. 30 мечников (ПКМ), разброс по глубине, напор 90 красных ──")
		_judge("A", await _scene("warrior", true))
	if only == "" or only == "B":
		print("\n── B. 30 мечников без приказа, тот же разброс ──")
		_judge("B", await _scene("warrior", false))
	if only == "" or only == "C":
		print("\n── C. 30 двуручников (ПКМ), тот же разброс ──")
		_judge("C", await _scene("swordsman", true))
	_finish()
