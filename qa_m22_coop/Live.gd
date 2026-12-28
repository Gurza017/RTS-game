extends Node
## ═════════════════════════════════════════════════════════════════════════════
## КООП-ПРОГОН «ИГРОК (БОТ) + КРАСНЫЙ ПРОТИВ ОРДЫ» НА ЛЮБОЙ КАРТЕ (ТЗ 22.12.2026-2)
## ═════════════════════════════════════════════════════════════════════════════
## Партия поднимается через меню («Сражение» → карта → «Старт»). Измеритель:
## таблица по контрольным минутам, траты игрока по статьям, волны орды, лагерь.
##   <godot> --headless --path . res://qa_m22_coop/Live.tscn -- "map=Main 4" minutes=90 mult=4
##       bot=full|eco    full — строит, нанимает, улучшает, обороняет и ходит в вылазки;
##                       eco — только хозяйство и дома: красный воюет один
##       waves=0|1|2     сложность волн;  seed=N;  save=минута (слот 92, для FPS)
const _Opt := preload("res://scripts/perf_config.gd")
const _CMap := preload("res://scripts/map/CustomMap.gd")
const _Forge := preload("res://scripts/forge_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")
const _SL := preload("res://scripts/SaveLoadManager.gd")
const P := 0
const E := 1
const G := 2
const RW := Constants.RESOURCE_WOOD
const RG := Constants.RESOURCE_GOLD
const RS := Constants.RESOURCE_STONE
const RF := Constants.RESOURCE_FOOD
const MARKS := [5, 10, 15, 20, 25, 30, 35, 40, 50, 60, 70, 80, 90]

var minutes := 90.0
var mult := 4
var map := "Main 4"
var bot := "full"
var save_at := -1
var slot := 92
var main = null
var _g0 := 0.0
var _next := 0.0
var _last_m := -1
var _done := false
var _fords: Array = []
var _spent := {"здания": 0.0, "башни": 0.0, "склады": 0.0, "кузница": 0.0, "войска": 0.0}
var _wave_log: Array = []
var _waves_seen := 0
var _lull_from := -1.0
var _lull_max := 0.0
var _lull_sum := 0.0
var _busy_t := 0.0
var _towers_built := 0
var _towers_max := 0
var _task_t := -1e9
var _rr := 0
var _worst := 0.0
var _heavy := 0
var _frames := 0
var _short := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("minutes="): minutes = float(s.substr(8))
		elif s.begins_with("mult="): mult = int(s.substr(5))
		elif s.begins_with("map="): map = s.substr(4)
		elif s.begins_with("bot="): bot = s.substr(4)
		elif s.begins_with("waves="): _Diff.set_horde_waves(int(s.substr(6)))
		elif s.begins_with("save="): save_at = int(s.substr(5))
		elif s.begins_with("slot="): slot = int(s.substr(5))
	call_deferred("_run")

func _run() -> void:
	var menu: Node = load("res://scenes/MainMenu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	for i in 4: await get_tree().process_frame
	menu.show_page("battle")
	menu.custom_map_pick(map)
	menu.battle_set_mode(1)
	menu.battle_start_pressed()
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 200000:
		var m: Variant = GameManager.main
		if m != null and is_instance_valid(m) and m.get("hud") != null and get_tree().current_scene == m: break
		await get_tree().process_frame
	main = GameManager.main
	for i2 in 20: await get_tree().process_frame
	for f in _CMap.ford_centres(): _fords.append(f)
	var h: Vector3 = main.PLAYER_BASE_ANCHOR
	_fords.sort_custom(func(a, b): return a.distance_to(h) < b.distance_to(h))
	print("СТАРТ %s: союз %s, волны «%s», бот %s, бродов %d, орда %d бойцов / %d построек, красный %s" % [map, Constants.allied(P, E),
		_Diff.horde_waves_label(), bot, _fords.size(), _alive("goblin_units").size(), _blds("goblin_buildings").size(), "есть" if main.enemy_ai != null else "нет"])
	_g0 = Unit.game_sec
	_Opt.tick_meter = true
	Engine.physics_ticks_per_second = 60 * mult
	Engine.max_physics_steps_per_frame = 6 * mult      # 8× — часы партии отбрасывают длинный шаг
	Engine.time_scale = float(mult)

func _alive(g: String) -> Array:
	return get_tree().get_nodes_in_group(g).filter(func(u): return is_instance_valid(u) and u is Unit and not u.is_dead())

func _blds(g: String, id: String = "", done: bool = false) -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group(g):
		if not is_instance_valid(b) or not (b is Building) or b.is_dead(): continue
		var site: bool = b.is_in_group("construction_sites")
		if done and site: continue
		var bid: String = String(b.get("target_id")) if site else String(b.building_id)
		if id == "" or bid == id or (id == "house" and bid.begins_with("house")): out.append(b)
	return out

func _res(f: int, r: int) -> float:
	return ResourceManager.get_amount(f, r)

func _cost_sum(c: Dictionary) -> float:
	var s := 0.0
	for k in c: s += float(c[k])
	return s

func _workers() -> Array:
	return _alive("player_units").filter(func(u): return u is Worker and u.visible)

func _squads() -> Array:
	var out: Array = []
	for sq in GameManager.squads_of_faction(P):
		var live: Array = []
		for u in (sq as Dictionary).get("members", []):
			if is_instance_valid(u) and u is Unit and not u.is_dead() and not (u is Worker) and u.visible and not u.garrisoned: live.append(u)
		if not live.is_empty(): out.append(live)
	return out

# ── БОТ ──────────────────────────────────────────────────────────────────────
func _spot(id: String, c: Vector3, r0: float, r1: float) -> Vector3:
	var size: Vector3 = (GameManager.worker_buildings().get(id, {}) as Dictionary).get("size", Vector3(3, 2, 3))
	var nodes: Array = get_tree().get_nodes_in_group("resource_nodes").filter(func(n): return is_instance_valid(n) and n.global_position.distance_to(c) < r1 + 8.0)
	var r: float = r0
	while r <= r1:
		var n: int = maxi(int(TAU * r / 4.0), 6)
		for k in range(n):
			var a: float = TAU * float(k) / float(n) + r * 0.37
			var x: float = c.x + cos(a) * r
			var z: float = c.z + sin(a) * r
			if absf(x) > main.MAP_CLAMP_X or absf(z) > main.MAP_CLAMP_Z or not GameManager.is_passable(x, z): continue
			if not main.can_build_at(x, z) or not main.build_spot_free(x, z, id, size): continue
			var ok := true
			for rn in nodes:
				if Vector2(rn.global_position.x - x, rn.global_position.z - z).length() < maxf(size.x, size.z) * 0.5 + 2.0:
					ok = false
					break
			if ok: return Vector3(x, GameManager.get_terrain_height(x, z), z)
		r += 3.0
	return Vector3.INF

func _lay(id: String, c: Vector3, r0: float, r1: float, crew_n: int, kind: String = "") -> bool:
	var bid: String = GameManager.next_house_variant() if id == "house" else id
	if not GameManager.build_unlocked(P, bid): return false
	var cost: Dictionary = GameManager.build_cost_for(P, bid) if kind == "" else GameManager.tower_kind_cost(P, kind)
	if not ResourceManager.can_afford(P, cost):
		_short[id] = int(_short.get(id, 0)) + 1
		return false
	var at: Vector3 = _spot(bid, c, r0, r1)
	if not at.is_finite(): return false
	var ws: Array = _workers()
	ws.sort_custom(func(a, b): return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	if ws.is_empty() or GameManager.net_lay_build(P, bid, at, ws.slice(0, crew_n), false, false, kind) == null: return false
	_spent["башни" if id == "tower" else "здания"] += _cost_sum(cost)
	return true

func _economy(home: Vector3) -> void:
	var mk: Array = _blds("player_buildings", "market", true)
	if not mk.is_empty():
		for need in [[RW, 1500.0], [RF, 600.0], [RG, 1000.0], [RS, 1000.0]]:
			if _res(P, need[0]) >= need[1]: continue
			for r in [RW, RG, RS]:
				var spare: float = _res(P, r) - 3000.0
				if r != need[0] and spare >= 200.0 and mk[0].trade(P, r, need[0], minf(spare, 2500.0)): break
			break
	var ws: Array = _workers()
	var by := {RW: 0, RG: 0, RS: 0}
	for w in ws:
		var gt = w.gather_target
		if gt != null and is_instance_valid(gt) and by.has(gt.resource_type): by[gt.resource_type] += 1
	var pens: Array = get_tree().get_nodes_in_group("sheep_pens").filter(func(p): return is_instance_valid(p) and int(p.get("faction")) == P and not p.is_in_group("construction_sites"))
	var want := {RW: 0.42, RG: 0.33, RS: 0.25}
	var nodes: Array = []
	for w2 in ws:
		if w2.has_job(): continue
		var sent := false
		for pn in pens:
			if ws.filter(func(x): return x.farm_pen() == pn).size() < 4:
				w2.command_farm_pen(pn)
				sent = true
				break
		if sent: continue
		if nodes.is_empty(): nodes = get_tree().get_nodes_in_group("resource_nodes")
		var tot: float = maxf(by[RW] + by[RG] + by[RS], 1.0)
		var pick: int = RW
		var worst := -9.0
		for r2 in want:
			if want[r2] - by[r2] / tot > worst:
				worst = want[r2] - by[r2] / tot
				pick = r2
		var best = null
		for pass_r in [pick, RW]:
			var bd := 1e18
			for n in nodes:
				if not is_instance_valid(n) or n.resource_type != pass_r or not n.is_gatherable(): continue
				var d: float = n.global_position.distance_squared_to(w2.global_position) + n.global_position.distance_squared_to(home) * 0.5
				if d < bd and n.global_position.distance_to(home) < 130.0:
					bd = d
					best = n
			if best != null: break
		if best != null:
			w2.command_gather(best)
			by[best.resource_type] = int(by.get(best.resource_type, 0)) + 1

const PLAN := [["castle", 1, 0.0], ["sheep_pen", 1, 0.5], ["house", 3, 0.5], ["barracks", 1, 1.5], ["storehouse", 1, 3.0], ["house", 6, 3.0], ["sheep_pen", 2, 4.0],
	["archery", 1, 4.5], ["smithy", 1, 6.0], ["market", 1, 6.5], ["storehouse", 2, 8.0], ["sheep_pen", 3, 9.0], ["house", 10, 9.0], ["barracks", 2, 12.0], ["house", 16, 20.0], ["barracks", 3, 26.0]]

func _build(home: Vector3, m: float) -> void:
	if _blds("player_buildings").filter(func(b): return b.is_in_group("construction_sites")).size() >= 3: return
	for row in PLAN:
		var id: String = row[0]
		if m < row[2] or _blds("player_buildings", id).size() >= int(row[1]): continue
		if bot == "eco" and id in ["barracks", "archery", "smithy"]: continue
		if _lay(id, home, 0.0 if id == "castle" else 12.0, 18.0 if id == "castle" else 50.0, 15 if id == "castle" else 4): return
		if id in ["castle", "barracks", "sheep_pen"]: return

## Дилемма: статьи по очереди, каждая берёт одну покупку, если по карману.
## Не по карману — ждать не будет, очередь идёт дальше (как торопливый игрок)
func _develop(home: Vector3, m: float) -> void:
	if m < 8.0: return
	for step in range(4):
		_rr += 1
		match _rr % 4:
			0:
				var n: int = _blds("player_buildings", "tower").size()
				var c: Vector3 = _fords[_towers_built % mini(_fords.size(), 2)] if not _fords.is_empty() else home
				c = c.lerp(home, 0.35)
				if n < 40 and _lay("tower", c, 0.0, 34.0, 6, "archers" if _towers_built % 2 == 0 else "ballista"):
					_towers_built += 1
					return
			1:
				for key in ["wood", "gold", "stone", "meat"]:
					var c2: Dictionary = GameManager.eco_cost(P, key)
					if c2.is_empty() or not ResourceManager.can_afford(P, c2): continue
					if GameManager.eco_level(P, key) > mini(GameManager.eco_level(P, "wood"), GameManager.eco_level(P, "gold")): continue
					if GameManager.eco_buy(P, key):
						_spent["склады"] += _cost_sum(c2)
						return
			2:
				var sms: Array = _blds("player_buildings", "smithy", true)
				if sms.is_empty() or not String(sms[0].research_id).is_empty(): continue
				for nd in _Forge.all_nodes():
					var id: String = String(nd.get("id", ""))
					if id == "" or not GameManager.can_research(P, id): continue
					var c3: Dictionary = _UCfg.upgrade_cost(_UCfg.get_upgrade_slot(id))
					if ResourceManager.can_afford(P, c3) and sms[0].research(id):
						_spent["кузница"] += _cost_sum(c3)
						return
			3:
				for b in _blds("player_buildings", "", true):
					if b.building_id == "tower" and b.has_method("fort_cost") and ResourceManager.can_afford(P, b.fort_cost()) and not b.fort_cost().is_empty():
						var c4: float = _cost_sum(b.fort_cost())
						if b.fort_start():
							_spent["башни"] += c4
							return

func _train(m: float) -> void:
	# Армия и развитие по очереди: от шести отрядов найм стоит две минуты из трёх —
	# копится на башни, склады и кузницу (как игрок, а не «всё в пехоту»)
	var hold: bool = bot == "full" and m > 8.0 and int(m) % 3 != 0 and _squads().size() >= (6 if m < 25.0 else 12)
	for b in _blds("player_buildings", "", true):
		if b.production_queue.size() >= 2: continue
		var uid := ""
		match String(b.building_id):
			"castle": uid = "worker" if _workers().size() + b.production_queue.size() < 50 else ""
			"barracks": uid = "warrior" if m > 10.0 and randi() % 3 == 0 else "spearman"
			"archery": uid = "archer"
		if uid == "" or (hold and uid != "worker") or (bot == "eco" and uid != "worker") or GameManager.unit_locked(P, uid) or not GameManager.pop_allows(P, uid): continue
		var c: Dictionary = GameManager.train_cost_for(P, b.building_id, uid)
		if ResourceManager.can_afford(P, c) and b.train_from_config(uid): _spent["войска"] += _cost_sum(c)

func _army(home: Vector3, ally: Vector3, m: float, gs: float) -> void:
	if gs - _task_t < 15.0: return
	var sq: Array = _squads()
	if sq.is_empty(): return
	_task_t = gs
	var at := Vector3.INF
	var bd := 85.0 if GameManager.truce_left() <= 0.0 else 32.0      # под перемирием спящую охрану не трогаем
	for u in _alive("goblin_units"):
		var d: float = minf(u.global_position.distance_to(home), u.global_position.distance_to(ally))
		if d < bd and not u.dormant:
			bd = d
			at = u.global_position
	var all: Array = []
	if at.is_finite():
		for s in sq: all.append_array(s)
	else:
		at = (_fords[0] if not _fords.is_empty() else home).lerp(home, 0.3)
		for s2 in sq: all.append_array(s2)
		# Вылазка раз в десять минут половиной армии: рудник или лагерь
		if m >= 22.0 and sq.size() >= 12 and int(m) % 10 < 4 and GameManager.truce_left() <= 0.0:
			var tg = null
			var td := 1e9
			for b in _blds("goblin_buildings"):
				if String(b.building_id) == "troll_lair": continue
				if b.global_position.distance_to(home) < td:
					td = b.global_position.distance_to(home)
					tg = b
			if tg != null: at = tg.global_position
	var sm = main.selection_manager
	sm.select_units(all)
	sm.order_at_world(at, true)
	sm._clear_selection()

# ── ЗАМЕР ────────────────────────────────────────────────────────────────────
func _dmg(f: int) -> float:
	var s := 0.0
	var d: Variant = GameManager.tm_damage_out.get(f)
	if d is Dictionary:
		for k in d: s += float(d[k])
	return s

func _row(m: int) -> void:
	var gai = main.goblin_ai
	var tw: int = _blds("player_buildings", "tower", true).size()
	var chief := 0.0
	var huts := 0
	for b in _blds("goblin_buildings"):
		if b.building_id == "goblin_chief_hut": chief = b.current_health
		elif b.building_id == "goblin_hut": huts += 1
	var pu: Array = _alive("player_units")
	var ru: Array = _alive("enemy_units")
	var pw: int = pu.filter(func(u): return u is Worker).size()
	var rw: int = ru.filter(func(u): return u is Worker).size()
	var nt: Dictionary = GameManager.tower_kind_cost(P, "archers")
	print("[ТОЧКА %d] игрок войск %d раб %d башен %d (след. %d) | красный войск %d раб %d башен %d | орда %d, хижин %d, главная %.0f, волн %d | урон П %.0f К %.0f О %.0f | склад П д%.0f з%.0f к%.0f е%.0f К д%.0f з%.0f к%.0f е%.0f | тик %.1f мс" % [
		m, pu.size() - pw, pw, tw, int(_cost_sum(nt)), ru.size() - rw, rw, _blds("enemy_buildings", "tower", true).size(), _alive("goblin_units").size(), huts, chief,
		int(gai.waves_launched) if gai != null else 0, _dmg(P), _dmg(E), _dmg(G), _res(P, RW), _res(P, RG), _res(P, RS), _res(P, RF),
		_res(E, RW), _res(E, RG), _res(E, RS), _res(E, RF), _Opt.tick_ms()])
	var eco := ""
	for k in ["wood", "stone", "gold", "meat"]: eco += "%s %d " % [k, GameManager.eco_level(P, k)]
	var rs := 0
	for nd in _Forge.all_nodes():
		if GameManager.is_researched(P, String(nd.get("id", ""))): rs += 1
	print("          траты %s | ступени складов %s| узлов кузницы %d из %d | построек П %d К %d" % [str(_spent), eco, rs, _Forge.all_nodes().size(),
		_blds("player_buildings", "", true).size(), _blds("enemy_buildings", "", true).size()])
	_Opt.tick_reset()

func _process(_d: float) -> void:
	if main == null or _done or _g0 <= 0.0 or not is_instance_valid(main): return
	var gs: float = Unit.game_sec - _g0
	var m: float = gs / 60.0
	if gs >= _next:
		var dt: float = 3.0
		_next = gs + dt
		var home: Vector3 = main.PLAYER_BASE_ANCHOR
		_build(home, m)
		_economy(home)
		_train(m)
		if bot == "full":
			_develop(home, m)
			_army(home, main.ENEMY_BASE_ANCHOR, m, gs)
		_towers_max = maxi(_towers_max, _blds("player_buildings", "tower", true).size())
		# «Пустое окно»: в поле нет ни одной волны и чужих на нашем берегу
		var gai = main.goblin_ai
		if gai != null and GameManager.truce_left() <= 0.0:
			var act: int = (gai.waves as Array).filter(func(w): return String(w["stage"]) != "home").size()
			if act == 0:
				if _lull_from < 0.0: _lull_from = gs
				_lull_max = maxf(_lull_max, gs - _lull_from)
				_lull_sum += dt
			else:
				_lull_from = -1.0
				_busy_t += dt
			if int(gai.waves_launched) > _waves_seen:
				_waves_seen = int(gai.waves_launched)
				var w: Dictionary = gai.waves[gai.waves.size() - 1] if not gai.waves.is_empty() else {}
				_wave_log.append("%d:%02d %s %d отр/%d б → %s" % [int(m), int(gs) % 60, w.get("tpl", "?"), (w.get("sids", []) as Array).size(), int(w.get("men0", 0)), w.get("name", "?")])
	if int(m) != _last_m:
		_last_m = int(m)
		if _last_m in MARKS: _row(_last_m)
		if _last_m == save_at:
			_SL.SAVE_DIR = "user://qa_saves/"
			print("СЕЙВ %d мин: «%s»" % [_last_m, _SL.save_game(main, slot, "coop %d" % _last_m)])
	var ph: int = int(main._phase)
	if ph == main.Phase.VICTORY or ph == main.Phase.DEFEAT or m >= minutes:
		_done = true
		_row(int(m))
		print("КОНЕЦ %s бот %s: %s на %d:%02d" % [map, bot, "ПОБЕДА" if ph == main.Phase.VICTORY else ("ПОРАЖЕНИЕ" if ph == main.Phase.DEFEAT else "срок"), int(m), int(gs) % 60])
		print("ВОЛНЫ (%d): %s" % [_wave_log.size(), "; ".join(_wave_log)])
		print("ОКНА: без волн в поле %.0f с из %.0f, самое длинное %.0f с | башен заложено %d, разом до %d | не по карману: %s" % [_lull_sum, _lull_sum + _busy_t, _lull_max, _towers_built, _towers_max, str(_short)])
		Engine.time_scale = 1.0
		get_tree().quit()
