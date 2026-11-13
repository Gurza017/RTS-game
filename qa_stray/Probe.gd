extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ДЕЗЕРТИРЫ» (ТЗ 11.11.2026, пятое письмо, п. 1)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: стоящие отряды (лучники, двуручники, мечники, копейщики) теряют
## одиночных бойцов — те отъезжают из строя, бредут в сторону или стоят в
## 10-20 м от отряда. Зонд ставит отряды у одиночных деревьев и рощиц (место
## строя накрывает ствол), ведёт их туда ПРИКАЗОМ ИГРОКА (SelectionManager.
## order_at_world), ждёт и считает оторвавшихся: боец дальше STRAY_M от своего
## места разметки или без соседа-однополчанина в ALONE_M.
##   -- wait=25 idle=30 [stance=attack|defense|hold] [trees=0] [knob=…]
## Вердиктов нет: печатает оторвавшихся с причиной (лес под местом, состояние,
## точка хода) и путь, пройденный ими за фазу покоя («бредут»).

const _Opt := preload("res://scripts/perf_config.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN
const E := Constants.FACTION_ENEMY
const STRAY_M := 2.0
const ALONE_M := 3.0

var main = null
var _args: Dictionary = {}
var _mine: Dictionary = {}
var _site: Vector3 = Vector3.ZERO
var _frames: int = 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	get_tree().create_timer(900.0).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился за 900 с")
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

func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float, f: Vector3) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var side := Vector3(-f.z, 0.0, f.x)
	var men: Array = []
	var slots: Array = []
	for i in range(n):
		var p: Vector3 = at + side * ((float(i % cols) - float(cols - 1) * 0.5) * gap) - f * (float(i / cols) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		u._facing = f
		slots.append(u.global_position)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	GameManager.squad_set_formation(sid, slots, f, false)
	return [sid, men]

func _stance(sid: int, st: String) -> void:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).set_stance(st)
	GameManager.on_squad_stance(sid, st)

func _alive(sid: int) -> Array:
	var out: Array = []
	if not GameManager.squads.has(sid):
		return out
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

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
			for ix in range(-3, 4):
				for iz in range(-3, 4):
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

const STATE_NAMES := ["IDLE", "MOVING", "ATTACKING", "GATHERING", "RETURNING", "BUILDING", "DEAD"]

## Оторвавшиеся в отряде: [боец, до места, до ближайшего своего]
func _strays(sid: int) -> Array:
	var men: Array = _alive(sid)
	var out: Array = []
	for x in men:
		var u := x as Unit
		var p: Vector3 = u.global_position
		var d_post: float = Vector2(u.post_pos.x - p.x, u.post_pos.z - p.z).length()
		var near := 1e9
		for y in men:
			if y == x:
				continue
			var q: Vector3 = (y as Unit).global_position
			near = minf(near, Vector2(q.x - p.x, q.z - p.z).length())
		if d_post > STRAY_M or near > ALONE_M:
			out.append([u, d_post, near])
	return out

func _report(tag: String, sids: Array, names: Dictionary, path: Dictionary) -> int:
	var total := 0
	print("\n── %s ──" % tag)
	for sid in sids:
		var st: Array = _strays(int(sid))
		var men: Array = _alive(int(sid))
		var states: Dictionary = {}
		for x in men:
			var sn: String = STATE_NAMES[int((x as Unit).state)]
			states[sn] = int(states.get(sn, 0)) + 1
		print("  отряд %d (%s): живых %d, оторвалось %d; состояния %s" % [int(sid), String(names[sid]), men.size(), st.size(), str(states)])
		total += st.size()
		var shown := 0
		for e in st:
			if shown >= 6:
				break
			shown += 1
			var u := e[0] as Unit
			var p: Vector3 = u.global_position
			var walked: float = float(path.get(u.get_instance_id(), 0.0))
			print("     боец: до места %.1f м, до своих %.1f м, %s; лес под местом %s, лес под ногами %s; точка хода в %.1f м; прошёл за фазу %.1f м; обход %d, вызволение %.1f, цель %s" % [
				float(e[1]), float(e[2]), STATE_NAMES[int(u.state)],
				str(GameManager.army.forest_at(u.post_pos.x, u.post_pos.z)),
				str(GameManager.army.forest_at(p.x, p.z)),
				Vector2(u.move_target.x - p.x, u.move_target.z - p.z).length() if u.state == Unit.State.MOVING else -1.0,
				walked, u._atk_route.size() - u._atk_route_i, u._trunk_ignore,
				"есть" if (u.attack_target != null and is_instance_valid(u.attack_target)) else "нет"])
	return total

## Ждать n физкадров, копя путь каждого бойца
func _watch(n: int, sids: Array) -> Dictionary:
	var last: Dictionary = {}
	var path: Dictionary = {}
	for f in range(n):
		await get_tree().physics_frame
		if f % 6 != 0:
			continue
		for sid in sids:
			for x in _alive(int(sid)):
				var u := x as Unit
				var id: int = u.get_instance_id()
				var p: Vector3 = u.global_position
				var lp: Variant = last.get(id)
				if lp != null:
					var d: float = Vector2(p.x - (lp as Vector3).x, p.z - (lp as Vector3).z).length()
					if d > 0.05:
						path[id] = float(path.get(id, 0.0)) + d
				last[id] = p
	return path

func _run() -> void:
	_Opt.horde_edge_entry = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for nm in ["enemy_ai", "assault_event", "gnoll_ai", "cav_commander", "pig_boss_cmd",
			"raid_manager", "lair_director", "goblin_ai", "army_hq", "autosave"]:
		var nd = main.get(nm)
		if nd != null and is_instance_valid(nd):
			nd.set_process(false)
			nd.set_physics_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	_Opt.truce_strict = false
	for fac in [G, E]:
		for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
			if is_instance_valid(b) and b.has_method("take_damage"):
				b.take_damage(1e12)
	_purge_wild()
	await pframes(120)
	_purge_wild()
	await pframes(5)

	_site = _flat_spot(60.0, main.MAP_CLAMP_X - 80.0)
	main._clear_trees(_site, 70.0)
	main._clear_area_of_resources(_site, 70.0)
	await pframes(3)
	# Свои деревья: одиночные и рощица из трёх — под местами строёв
	var tree_pts: Array = []
	if int(_arg("trees", 1)) == 1:
		tree_pts = [Vector2(0.0, -24.0), Vector2(1.6, -8.5), Vector2(-1.2, 8.0), Vector2(0.4, 9.4), Vector2(1.5, 7.6), Vector2(0.0, 24.0)]
		for t in tree_pts:
			main._plant_tree(Vector2(_site.x + (t as Vector2).x, _site.z + (t as Vector2).y), ResourceNode.FOREST_WALL, 1.0)
	elif int(_arg("trees", 1)) == 2:
		# Рощицы, как на карте (Main._spawn_tree_cluster): место строя накрывает
		# край рощи — половина мест в лесу
		seed(int(_arg("seed", 11)))
		for cz in [-24.0, -8.0, 8.0, 24.0]:
			main._spawn_tree_cluster(_site + Vector3(-2.5, 0.0, float(cz) + 2.5), 9, 3.5, 1.5)
			tree_pts.append(Vector2(-2.5, float(cz) + 2.5))
	await pframes(10)

	var f := Vector3(-1.0, 0.0, 0.0)
	var kinds: Array = ["archer", "swordsman", "warrior", "spearman"]
	var counts: Array = [30, 30, 30, 60]
	var cols: Array = [10, 6, 10, 15]
	if _args.has("kinds"):
		kinds = Array(String(_args["kinds"]).split(","))
		counts = []
		cols = []
		for _k in kinds:
			counts.append(int(_arg("n", 60)))
			cols.append(int(_arg("cols", 15)))
	var zs: Array = [-24.0, -8.0, 8.0, 24.0]
	if kinds.size() < 4:
		zs = zs.slice(4 - kinds.size())
	var sids: Array = []
	var names: Dictionary = {}
	var start: Vector3 = _site + Vector3(30.0, 0.0, 0.0)
	for k in range(kinds.size()):
		var r: Array = _squad(String(kinds[k]), P, start + Vector3(0.0, 0.0, float(zs[k])), int(counts[k]), int(cols[k]), 0.55, f)
		sids.append(r[0])
		names[r[0]] = String(kinds[k])
	var st: String = String(_args.get("stance", "attack"))
	for sid in sids:
		_stance(int(sid), st)
	await pframes(120)
	print("\nЗОНД «ДЕЗЕРТИРЫ»: площадка %s, стойка «%s», деревьев %d; отряды %s" % [str(_site), st, tree_pts.size(), str(kinds)])
	_report("0. Перед приказом (стоят на чистом месте)", sids, names, {})

	# ── 1. Каждый отряд — приказом игрока на место, накрывающее дерево ──
	var sm = main.selection_manager
	for k in range(sids.size()):
		var men: Array = _alive(int(sids[k]))
		sm.selected_units = men.duplicate()
		sm.order_at_world(_site + Vector3(0.0, 0.0, float(zs[k])), false)
	sm.selected_units = []
	var path: Dictionary = await _watch(int(_arg("wait", 25) * 60.0), sids)
	_report("1. Через %.0f с после приказа «встать на дерево» (поодиночке)" % _arg("wait", 25), sids, names, path)

	# ── 2. Покой: никто не должен двигаться ──
	path = await _watch(int(_arg("idle", 30) * 60.0), sids)
	var moved := 0
	for id in path:
		if float(path[id]) > 1.0:
			moved += 1
	var n2: int = _report("2. Ещё %.0f с покоя" % _arg("idle", 30), sids, names, path)
	print("  ИТОГ покоя: оторвавшихся %d; бойцов, прошедших за покой больше 1 м: %d" % [n2, moved])

	# ── 3. Групповой приказ всей армией в сторону — сетка блоков мимо деревьев ──
	var all: Array = []
	for sid in sids:
		all.append_array(_alive(int(sid)))
	sm.selected_units = all.duplicate()
	sm.order_at_world(_site + Vector3(-3.0, 0.0, 1.0), false)
	sm.selected_units = []
	path = await _watch(int(_arg("wait", 25) * 60.0), sids)
	_report("3. Через %.0f с после группового приказа (блоки у деревьев)" % _arg("wait", 25), sids, names, path)
	path = await _watch(int(_arg("idle", 30) * 60.0), sids)
	moved = 0
	for id in path:
		if float(path[id]) > 1.0:
			moved += 1
	var n4: int = _report("4. Ещё %.0f с покоя" % _arg("idle", 30), sids, names, path)
	print("  ИТОГ покоя: оторвавшихся %d; бойцов, прошедших за покой больше 1 м: %d" % [n4, moved])

	# ── 5. Потери в стоящем отряде (как после боя): неполная шеренга ──
	var kill_n: int = int(_arg("kill", 3))
	if kill_n > 0:
		for sid in sids:
			var al: Array = _alive(int(sid))
			for i in range(mini(kill_n, al.size() - 1)):
				# выбиваем из середины и с края — как в бою
				var idx: int = (i * 7 + 3) % al.size()
				(al[idx] as Unit).take_damage(1e12)
				al.remove_at(idx)
		var osc: Dictionary = await _watch_osc(int(_arg("idle", 30) * 2.0 * 60.0), sids)
		var n5: int = _report("5. Через %.0f с после потерь %d на отряд" % [_arg("idle", 30) * 2.0, kill_n], sids, names, osc["path"])
		print("  ИТОГ потерь: оторвавшихся %d; качаний «ушёл дальше %.1f м — вернулся» всего %d, у бойцов %d" % [n5, STRAY_M, int(osc["swings"]), int(osc["swingers"])])
		for line in osc["log"]:
			print(line)

	# ── 6. Бой у стоящего отряда, потом покой (скриншоты 12.11: тела красных рядом) ──
	var foe_kind: String = String(_args.get("foe", "warrior"))
	var foe_n: int = int(_arg("foe_n", 12))
	if foe_n > 0:
		var foe_sids: Array = []
		for k in range(sids.size()):
			var al2: Array = _alive(int(sids[k]))
			if al2.is_empty():
				continue
			var c: Vector3 = GameManager._centroid_of(al2)
			var fs: Array = _squad(foe_kind, E, c + f * 9.0 + Vector3(0.0, 0.0, _arg("foe_dz", 0.0)), foe_n, 6, 0.6, -f)
			foe_sids.append(fs[0])
			GameManager.squad_attack_squad(int(fs[0]), int(sids[k]), true)
		var t_b := 0
		while t_b < 90 * 60:
			await pframes(30)
			t_b += 30
			var left := 0
			for fsid in foe_sids:
				left += _alive(int(fsid)).size()
			if left == 0:
				break
		print("
  бой фазы 6 кончился за %.1f с" % (float(t_b) / 60.0))
		var osc6: Dictionary = await _watch_osc(int(_arg("idle", 30) * 2.0 * 60.0), sids)
		var n6: int = _report("6. Через %.0f с после боя с %d «%s» на отряд" % [_arg("idle", 30) * 2.0, foe_n, foe_kind], sids, names, osc6["path"])
		print("  ИТОГ боя: оторвавшихся %d; качаний всего %d, у бойцов %d" % [n6, int(osc6["swings"]), int(osc6["swingers"])])
		for line in osc6["log"]:
			print(line)
	get_tree().quit()

## Ждать n физкадров, копя путь и КАЧАНИЯ: боец ушёл от места дальше STRAY_M,
## вернулся ближе 0.6 м, снова ушёл — «встал на пару секунд и опять сорвало»
func _watch_osc(n: int, sids: Array) -> Dictionary:
	var last: Dictionary = {}
	var path: Dictionary = {}
	var far: Dictionary = {}
	var sw: Dictionary = {}
	var log: Array = []
	for f in range(n):
		await get_tree().physics_frame
		if f % 6 != 0:
			continue
		for sid in sids:
			for x in _alive(int(sid)):
				var u := x as Unit
				var id: int = u.get_instance_id()
				var p: Vector3 = u.global_position
				var lp: Variant = last.get(id)
				if lp != null:
					var d: float = Vector2(p.x - (lp as Vector3).x, p.z - (lp as Vector3).z).length()
					if d > 0.05:
						path[id] = float(path.get(id, 0.0)) + d
				last[id] = p
				var dp: float = Vector2(u.post_pos.x - p.x, u.post_pos.z - p.z).length()
				var st: int = int(far.get(id, 0))
				if st == 0 and dp > STRAY_M:
					far[id] = 1
					sw[id] = int(sw.get(id, 0)) + 1
					if log.size() < 30:
						log.append("     t=%.1f отряд %d боец %d ушёл: до места %.1f, %s, ход %s, цель %s, разметка в %.1f м от места, slot %s" % [float(f) / 60.0, int(sid), id % 100000, dp, STATE_NAMES[int(u.state)], str(u.move_target.distance_to(u.post_pos) < 0.3), "есть" if (u.attack_target != null and is_instance_valid(u.attack_target)) else "нет", _slot_dist(int(sid), u), str(u.get("_slot_idx"))])
				elif st == 1 and dp < 0.6:
					far[id] = 0
	var swingers := 0
	var swings := 0
	for id2 in sw:
		swings += int(sw[id2])
		if int(sw[id2]) >= 2:
			swingers += 1
	return {"path": path, "swings": swings, "swingers": swingers, "log": log}

## Расстояние от post_pos бойца до ближайшего места разметки отряда
func _slot_dist(sid: int, u: Unit) -> float:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return -1.0
	var sl: Variant = (sq as Dictionary).get("slots")
	if sl == null:
		return -1.0
	var best := 1e9
	for v in (sl as Array):
		best = minf(best, Vector2((v as Vector3).x - u.post_pos.x, (v as Vector3).z - u.post_pos.z).length())
	return best
