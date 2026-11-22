extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ВЕТРЯНКА КРАСНЫХ» (ТЗ 14.11.2026, п. 5)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: армия красного ИИ бегает и гибнет не отрядами, а одиночками по всему
## полю. Сценарий: четыре отряда красных (копья, мечи, копья, лучники) против
## четырёх наших в 40 м; красным приказ даёт НАСТОЯЩИЙ план ИИ
## (EnemyAI._issue_plan, роль assault, угроза — ближайший наш), переиздаётся,
## как у ИИ, когда половина отряда стоит без дела. Наши — без приказов
## (авто-агро «вольно»). Каждые 0.5 с по красным отрядам: кучи (сцепка 2.5 м ×
## шаг рода) — доля бойцов вне самой большой кучи и одиночек (куча ≤ 2);
## каждая гибель красного — расстояние до ближайшего живого однополчанина
## («погиб в одиночку» — дальше 4 м). Вердиктов нет; A/B — knob=red_spread_targets:0.
##   -- [sec=80] [knob=…]

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const E := Constants.FACTION_ENEMY
const LINK_M := 2.5
const ALONE_DEATH_M := 4.0

var main = null
var _args: Dictionary = {}
var _mine: Dictionary = {}
var _site: Vector3 = Vector3.ZERO
var _frames: int = 0
var _red: Array = []          # sid красных
var _pl: Array = []           # sid наших
var _last_pos: Dictionary = {}   # id → [Vector3, sid]
var _deaths := 0
var _deaths_alone := 0
var _death_d_sum := 0.0
var _samples := 0
var _off_main_sum := 0.0
var _singles_sum := 0.0
var _clusters_sum := 0.0
var _live_sum := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	get_tree().create_timer(600.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 600 с")
		get_tree().quit())

func _arg(k: String, d: float) -> float:
	return float(_args.get(k, str(d)))

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _physics_process(_d: float) -> void:
	if main == null:
		return
	_frames += 1
	if _frames % 30 == 0:
		_purge_wild()
	if not _red.is_empty() and _frames % 6 == 0:
		_track_deaths()

func _purge_wild() -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or _mine.has(u.get_instance_id()):
			continue
		u.take_damage(1e12)

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	_mine[u.get_instance_id()] = true
	return u

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, f: Vector3) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	var side := Vector3(-f.z, 0.0, f.x)
	var slots: Array = []
	for i in range(n):
		var p: Vector3 = at + side * ((float(i % cols) - float(cols - 1) * 0.5) * gap) - f * (float(i / cols) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u._facing = f
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
	GameManager.squad_set_formation(sid, slots, f, false)
	return sid

func _alive(sid: int) -> Array:
	var out: Array = []
	if not GameManager.squads.has(sid):
		return out
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _centroid(men: Array) -> Vector3:
	var c := Vector3.ZERO
	for m in men:
		c += (m as Unit).global_position
	return c / float(maxi(men.size(), 1))

func _flat_spot(x0: float, x1: float) -> Vector3:
	var best := Vector3.ZERO
	var best_s := 1e9
	var hz: float = main.MAP_CLAMP_Z - 60.0
	var x: float = x0
	while x <= x1:
		var z: float = -hz
		while z <= hz:
			var h0: float = GameManager.get_terrain_height(x, z)
			var worst := 0.0
			var bad := false
			for ix in range(-5, 6):
				for iz in range(-4, 5):
					var qx: float = x + float(ix) * 10.0
					var qz: float = z + float(iz) * 10.0
					if GameManager.is_water(qx, qz) or GameManager.is_cliff(qx, qz):
						bad = true
					worst = maxf(worst, absf(GameManager.get_terrain_height(qx, qz) - h0))
			if not bad and worst < best_s:
				best_s = worst
				best = Vector3(x, 0.0, z)
			z += 12.0
		x += 12.0
	return best

## Гибель красного: где лёг и сколько до ближайшего живого однополчанина
func _track_deaths() -> void:
	var now_live: Dictionary = {}
	for sid in _red:
		for m in _alive(int(sid)):
			now_live[(m as Unit).get_instance_id()] = [(m as Unit).global_position, int(sid)]
	for id in _last_pos:
		if now_live.has(id):
			continue
		var p: Vector3 = _last_pos[id][0]
		var sid: int = int(_last_pos[id][1])
		var best := INF
		for id2 in now_live:
			if int(now_live[id2][1]) != sid:
				continue
			var q: Vector3 = now_live[id2][0]
			best = minf(best, Vector2(q.x - p.x, q.z - p.z).length())
		_deaths += 1
		if best > ALONE_DEATH_M:
			_deaths_alone += 1
		_death_d_sum += minf(best, 60.0)
	_last_pos = now_live

func _sample() -> void:
	for sid in _red:
		var men: Array = _alive(int(sid))
		var n: int = men.size()
		if n < 4:
			continue
		var link: float = LINK_M * (men[0] as Unit).formation_spacing_mult()
		var par: Array = []
		for i in range(n):
			par.append(i)
		for i in range(n):
			var pi: Vector3 = (men[i] as Unit).global_position
			for j in range(i + 1, n):
				var pj: Vector3 = (men[j] as Unit).global_position
				if Vector2(pi.x - pj.x, pi.z - pj.z).length() <= link:
					var a: int = _root(par, i)
					var b: int = _root(par, j)
					if a != b:
						par[a] = b
		var sizes: Dictionary = {}
		for i in range(n):
			var r: int = _root(par, i)
			sizes[r] = int(sizes.get(r, 0)) + 1
		var big := 0
		var singles := 0
		for r in sizes:
			big = maxi(big, int(sizes[r]))
			if int(sizes[r]) <= 2:
				singles += int(sizes[r])
		_samples += 1
		_live_sum += n
		_off_main_sum += float(n - big) / float(n)
		_singles_sum += float(singles) / float(n)
		_clusters_sum += float(sizes.size())

func _root(par: Array, i: int) -> int:
	while int(par[i]) != i:
		par[i] = par[int(par[i])]
		i = int(par[i])
	return i

func _issue(ai, sid: int) -> void:
	var men: Array = _alive(sid)
	if men.is_empty():
		return
	var c: Vector3 = _centroid(men)
	var best: Unit = null
	var bd := INF
	for ps in _pl:
		for m in _alive(int(ps)):
			var d: float = c.distance_to((m as Unit).global_position)
			if d < bd:
				bd = d
				best = m
	if best == null:
		return
	var course: Vector3 = best.global_position - c
	course.y = 0.0
	course = course.normalized() if course.length_squared() > 1e-4 else Vector3(-1, 0, 0)
	var plan := {"members": men, "role": "assault", "stance": "attack",
		"center": best.global_position, "course": course, "cols": 6, "sp": 0.58,
		"prey": best, "threat": best, "holds": false, "flank_close": false}
	ai._issue_plan(plan)

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	var ai = main.get("enemy_ai")
	for nm in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq", "autosave"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	for fac in [G, E, P]:
		for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
			if is_instance_valid(b) and b.has_method("take_damage"):
				b.take_damage(1e12)
	_purge_wild()
	await pframes(120)
	_purge_wild()
	await pframes(5)
	_site = _flat_spot(-main.MAP_CLAMP_X + 90.0, -40.0)
	main._clear_trees(_site, 100.0)
	main._clear_area_of_resources(_site, 100.0)
	await pframes(5)

	var fr := Vector3(-1.0, 0.0, 0.0)
	var rk: Array = ["spearman", "warrior", "spearman", "archer"]
	var pk: Array = ["spearman", "warrior", "spearman", "archer"]
	for i in range(4):
		var z: float = (float(i) - 1.5) * 9.0
		_red.append(_squad(String(rk[i]), E, _site + Vector3(22.0 + (8.0 if rk[i] == "archer" else 0.0), 0.0, z), 30, 6, 0.6, fr))
		_pl.append(_squad(String(pk[i]), P, _site + Vector3(-22.0 - (8.0 if pk[i] == "archer" else 0.0), 0.0, z), 30, 6, 0.6, -fr))
	await pframes(10)
	print("\nЗОНД «ВЕТРЯНКА КРАСНЫХ»: площадка %s, ручка red_spread_targets=%s" % [str(_site), str(_Opt.red_spread_targets)])
	for sid in _red:
		_issue(ai, int(sid))
	var secs: int = int(_arg("sec", 80))
	var last_issue: Dictionary = {}
	for s in range(secs * 2):
		await pframes(30)
		_sample()
		if s % 4 == 0:
			for sid in _red:
				var men: Array = _alive(int(sid))
				if men.is_empty():
					continue
				var idle := 0
				for m in men:
					if (m as Unit).state == Unit.State.IDLE:
						idle += 1
				if idle * 2 >= men.size():
					_issue(ai, int(sid))
					last_issue[sid] = int(last_issue.get(sid, 0)) + 1
		if s % 20 == 19:
			var rl := 0
			var pl := 0
			for sid in _red:
				rl += _alive(int(sid)).size()
			for sid in _pl:
				pl += _alive(int(sid)).size()
			print("  t=%d с: красных %d, наших %d; вне главной кучи %.1f %%, одиночек %.1f %%, куч на отряд %.2f; гибелей %d, из них в одиночку %d" % [
				(s + 1) / 2, rl, pl, 100.0 * _off_main_sum / maxf(_samples, 1), 100.0 * _singles_sum / maxf(_samples, 1),
				_clusters_sum / maxf(_samples, 1), _deaths, _deaths_alone])
	var rl2 := 0
	var pl2 := 0
	for sid in _red:
		rl2 += _alive(int(sid)).size()
	for sid in _pl:
		pl2 += _alive(int(sid)).size()
	print("\nИТОГ ВЕТРЯНКИ (ручка %s): красных %d/120, наших %d/120; вне главной кучи %.1f %%, одиночек %.1f %%, куч на отряд %.2f; гибелей %d, в одиночку %d (%.0f %%), до однополчанина в среднем %.1f м; переизданий %s" % [
		str(_Opt.red_spread_targets), rl2, pl2, 100.0 * _off_main_sum / maxf(_samples, 1), 100.0 * _singles_sum / maxf(_samples, 1),
		_clusters_sum / maxf(_samples, 1), _deaths, _deaths_alone, 100.0 * float(_deaths_alone) / maxf(_deaths, 1),
		_death_d_sum / maxf(_deaths, 1), str(last_issue)])
	get_tree().quit()
