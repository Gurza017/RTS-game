extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «РАЗГРОМ НА ШТУРМЕ» (ТЗ 12.11.2026, письмо 10)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: прокачанные копейщики игрока на штурме базы красного «будто не
## наносили урона». Кузница сторон — из автосейва партии 12.11 14:14 (игрок:
## всё древо копейщика без общих улучшений; красный: swords/armor/helmets/
## shields/boots + копейщик 1a-2c). Вердиктов нет — числа:
##   D. Дуэль копейщик на копейщика (жизни ×100): урон за удар и в секунду
##      в обе стороны, красный в «Защите» и в «Атаке»
##   M. Отрядный бой: n_p отрядов игрока по 60 идут на n_e отрядов красного
##      в «Защите»; живые по секундам, урон сторон, доля бьющих в контакте
##   -- [red_general=1] [red_stance=defense] [p_rank=0] [e_rank=2] [n_p=4]
##      [n_e=4] [e_men=30] [sec=40] [only=dm] [p_general=0]

const _Opt := preload("res://scripts/perf_config.gd")
const _UStats := preload("res://scripts/unit_stats_config.gd")
const P := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY
const G := Constants.FACTION_GOBLIN

const RES_P := ["spearman_1a", "spearman_1b", "spearman_1c", "spearman_1d", "spearman_2a",
	"spearman_2b", "spearman_2c", "spearman_2d", "spearman_3b", "spearman_3a"]
const RES_E_KIND := ["spearman_1c", "spearman_2c", "spearman_1a", "spearman_1b", "spearman_2a", "spearman_2b"]
const GENERAL := ["swords", "helmets", "shields", "armor", "boots", "banner", "arrows"]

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

func _alive_all(sids: Array) -> Array:
	var out: Array = []
	for s in sids:
		out.append_array(_alive(int(s)))
	return out

func _hp(men: Array) -> float:
	var h := 0.0
	for m in men:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			h += (m as Unit).current_health
	return h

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

func _kill(men: Array) -> void:
	for m in men:
		if is_instance_valid(m) and not (m as Unit).is_dead():
			(m as Unit).take_damage(1e12)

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
	for fac in [G, E, P]:
		for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
			if is_instance_valid(b) and b.has_method("take_damage"):
				b.take_damage(1e12)
	_purge_wild()
	await pframes(120)
	_purge_wild()
	await pframes(5)
	_site = _flat_spot(60.0, main.MAP_CLAMP_X - 80.0)
	main._clear_trees(_site, 80.0)
	main._clear_area_of_resources(_site, 80.0)
	await pframes(3)

	# Кузница сторон — как в автосейве партии
	var res_e: Array = RES_E_KIND.duplicate()
	if int(_arg("red_general", 1)) == 1:
		res_e.append_array(GENERAL)
	var res_p: Array = RES_P.duplicate()
	if int(_arg("p_general", 0)) == 1:
		res_p.append_array(GENERAL)
	for r in res_p:
		GameManager.finish_research(P, String(r))
	for r2 in res_e:
		GameManager.finish_research(E, String(r2))
	print("\nЗОНД «РАЗГРОМ НА ШТУРМЕ»: площадка %s; кузница игрока %s; красного %s" % [str(_site), str(res_p), str(res_e)])

	var only: String = String(_args.get("only", "dm"))
	if "d" in only:
		await _duel("defense")
		await _duel("attack")
	if "m" in only:
		await _mass()
	if "g" in only:
		await _rear(String(_args.get("gob", "goblin_rider")))
	get_tree().quit()

## ── D. Дуэль: урон за удар и в секунду ──
func _duel(e_stance: String) -> void:
	var f := Vector3(-1.0, 0.0, 0.0)
	var a: Array = _squad("spearman", P, _site + Vector3(1.0, 0.0, 0.0), 1, 1, 0.6, f)
	var b: Array = _squad("spearman", E, _site + Vector3(-1.0, 0.0, 0.0), 1, 1, 0.6, -f)
	_stance(int(b[0]), e_stance)
	var pu: Unit = a[1][0]
	var eu: Unit = b[1][0]
	await pframes(5)
	var p_hp0: float = pu.max_health
	var e_hp0: float = eu.max_health
	pu.max_health *= 100.0
	pu.current_health = pu.max_health
	eu.max_health *= 100.0
	eu.current_health = eu.max_health
	pu.command_attack(eu, true, false, true)
	eu.command_attack(pu, true, false, true)
	await pframes(60)
	var ph0: float = pu.current_health
	var eh0: float = eu.current_health
	var secs := 20.0
	await pframes(int(secs * 60.0))
	var to_e: float = eh0 - eu.current_health
	var to_p: float = ph0 - pu.current_health
	var hit_p: float = pu._strike_damage() + pu._upgrade_damage_bonus()
	var hit_e: float = eu._strike_damage() + eu._upgrade_damage_bonus()
	print("\n── D. Дуэль, красный в «%s» ──" % e_stance)
	print("  игрок: жизнь %.0f, удар (до брони) %.1f, кд %.2f с, защита %.1f | красный: жизнь %.0f, удар %.1f, кд %.2f с, защита %.1f" % [
		p_hp0, hit_p, pu.attack_cooldown, _def(pu), e_hp0, hit_e, eu.attack_cooldown, _def(eu)])
	print("  за %.0f с: игрок нанёс %.0f (%.1f/с, %.1f%% жизни красного в с), красный нанёс %.0f (%.1f/с, %.1f%% жизни игрока в с)" % [
		secs, to_e, to_e / secs, 100.0 * to_e / secs / e_hp0, to_p, to_p / secs, 100.0 * to_p / secs / p_hp0])
	print("  секунд до гибели один на один: игрок убивает за %.1f с, красный — за %.1f с" % [
		e_hp0 / maxf(to_e / secs, 0.01), p_hp0 / maxf(to_p / secs, 0.01)])
	_kill([pu, eu])
	await pframes(30)

## Полная защита — та же сумма, что в Unit.take_damage
func _def(u: Unit) -> float:
	return u.defense + u.armor + GameManager.get_upgrade(u.faction, "defense") 		+ GameManager.unit_bonus(u.faction, u.stat_id, "bonus_armor") 		+ GameManager.unit_bonus(u.faction, u.stat_id, "bonus_defense") 		+ u.vet_armor + u.vet_defense + _UStats.stance_stat(u.stance, "defense_bonus", 0.0)

## ── M. Отрядный бой: штурм копейщиками на «Защиту» ──
func _mass() -> void:
	var n_p: int = int(_arg("n_p", 4))
	var n_e: int = int(_arg("n_e", 4))
	var e_men: int = int(_arg("e_men", 30))
	var f := Vector3(-1.0, 0.0, 0.0)          # игрок наступает по −X
	var p_sids: Array = []
	var e_sids: Array = []
	for k in range(n_p):
		var r: Array = _squad("spearman", P, _site + Vector3(22.0, 0.0, (float(k) - float(n_p - 1) * 0.5) * 9.5), 60, 15, 0.55, f)
		p_sids.append(r[0])
		if int(_arg("p_rank", 0)) > 0:
			main.grant_squad_veterancy(int(r[0]), int(_arg("p_rank", 0)), int(_arg("p_rank", 0)), [])
	for k2 in range(n_e):
		var r2: Array = _squad("spearman", E, _site + Vector3(0.0, 0.0, (float(k2) - float(n_e - 1) * 0.5) * 9.5), e_men, 15, 0.55, -f)
		e_sids.append(r2[0])
		_stance(int(r2[0]), String(_args.get("red_stance", "defense")))
		if int(_arg("e_rank", 2)) > 0:
			main.grant_squad_veterancy(int(r2[0]), int(_arg("e_rank", 2)), int(_arg("e_rank", 2)), [])
	await pframes(30)
	var pm: Array = _alive_all(p_sids)
	var em: Array = _alive_all(e_sids)
	print("\n── M. Штурм: %d × 60 копейщиков игрока (ранг %d) на %d × %d красных (ранг %d, «%s») ──" % [
		n_p, int(_arg("p_rank", 0)), n_e, e_men, int(_arg("e_rank", 2)), String(_args.get("red_stance", "defense"))])
	print("  жизнь бойца: игрок %.0f, красный %.0f" % [(pm[0] as Unit).max_health, (em[0] as Unit).max_health])
	var p0: int = pm.size()
	var e0: int = em.size()
	var php0: float = _hp(pm)
	var ehp0: float = _hp(em)
	for k3 in range(p_sids.size()):
		var foe_sid: int = int(e_sids[k3 % e_sids.size()])
		if String(_args.get("order", "player")) == "player":
			# Как ПКМ игрока (SelectionManager): каждому — command_attack с замком
			var fm: Array = _alive(foe_sid)
			for x in _alive(int(p_sids[k3])):
				(x as Unit).command_attack(fm[0], true, true, true)
		else:
			GameManager.squad_attack_squad(int(p_sids[k3]), foe_sid, true)
	var secs: int = int(_arg("sec", 40))
	var sc: Dictionary = {}
	for x0 in pm + em:
		sc[(x0 as Unit).get_instance_id()] = (x0 as Unit)._strike_count
	var strike_frames := 0
	var contact_frames := 0
	for s in range(secs):
		await pframes(60)
		var pa: Array = _alive_all(p_sids)
		var ea: Array = _alive_all(e_sids)
		# Кто из игрока в контакте (враг на длине оружия + 0.3) и кто из них в ATTACKING
		var near := 0
		var atk := 0
		for x in pa:
			var u := x as Unit
			var up: Vector3 = u.global_position
			if GameManager.army.enemy_near(up.x, up.z, u.faction, u.reach() + 0.3):
				near += 1
				if u.state == Unit.State.ATTACKING:
					atk += 1
		contact_frames += near
		strike_frames += atk
		if int(_arg("trace", 0)) == 1 and not pa.is_empty() and not ea.is_empty():
			var u0: Unit = pa[0]
			var tg = u0.attack_target
			var e0u: Unit = ea[0]
			print("    t=%d центры: игрок x %+.1f, красный x %+.1f; боец игрока %s цель %s в %.1f м, досягаемость %.2f, кд %.2f; красный %s цель %s" % [
				s + 1, GameManager._centroid_of(pa).x - _site.x, GameManager._centroid_of(ea).x - _site.x,
				Unit.State.keys()[u0.state], str(tg != null and is_instance_valid(tg)),
				u0.global_position.distance_to((tg as Node3D).global_position) if (tg != null and is_instance_valid(tg)) else -1.0,
				u0.reach(), u0._attack_timer, Unit.State.keys()[e0u.state], str(e0u.attack_target != null and is_instance_valid(e0u.attack_target))])
		if s % 4 == 3:
			print("    ударили за 4 с: игрок %s | красный %s" % [_strikers(pa, sc), _strikers(ea, sc)])
			sc.clear()
			for x2 in pa + ea:
				sc[(x2 as Unit).get_instance_id()] = (x2 as Unit)._strike_count
		if s % 4 == 3 or pa.is_empty() or ea.is_empty():
			print("  t=%2d с: игрок %3d (в контакте %3d, из них в атаке %3d, паника %d), красный %3d; урон по красным %.0f, по игроку %.0f" % [
				s + 1, pa.size(), near, atk, _panicking(pa), ea.size(), ehp0 - _hp(ea) + (e0 - ea.size()) * 0.0, php0 - _hp(pa)])
		if pa.is_empty() or ea.is_empty():
			break
	var pa2: Array = _alive_all(p_sids)
	var ea2: Array = _alive_all(e_sids)
	print("  ИТОГ: игрок %d → %d (−%d), красный %d → %d (−%d); размен %.2f красных за нашего" % [
		p0, pa2.size(), p0 - pa2.size(), e0, ea2.size(), e0 - ea2.size(), float(e0 - ea2.size()) / maxf(float(p0 - pa2.size()), 1.0)])
	_kill(pa2)
	_kill(ea2)
	await pframes(30)

func _panicking(men: Array) -> int:
	var k := 0
	for m in men:
		var v: Variant = (m as Unit).get("_panicked")
		if v != null and bool(v):
			k += 1
	return k

## Сколько бойцов ударило с прошлого снимка, по фактическому ряду (0 — передний)
func _strikers(men: Array, sc: Dictionary) -> String:
	var by: Array = [[0, 0], [0, 0], [0, 0], [0, 0]]
	var tot := 0
	for m in men:
		var u := m as Unit
		var r: int = clampi(u._live_rank, 0, 3)
		by[r][1] += 1
		var was: Variant = sc.get(u.get_instance_id())
		if was != null and u._strike_count > int(was):
			by[r][0] += 1
			tot += 1
	return "%d из %d (ряд 0: %d/%d, 1: %d/%d, 2: %d/%d, 3+: %d/%d)" % [tot, men.size(),
		by[0][0], by[0][1], by[1][0], by[1][1], by[2][0], by[2][1], by[3][0], by[3][1]]

## ── G. Гоблины бьют в тыл красным, связанным боем с игроком ──
func _rear(gkind: String) -> void:
	var f := Vector3(-1.0, 0.0, 0.0)
	var p: Array = _squad("spearman", P, _site + Vector3(3.0, 0.0, 0.0), 60, 15, 0.55, f)
	var e: Array = _squad("spearman", E, _site + Vector3(0.0, 0.0, 0.0), 30, 15, 0.55, -f)
	_stance(int(e[0]), "defense")
	var g: Array = _squad(gkind, G, _site + Vector3(-22.0, 0.0, 0.0), 30, 10, 0.8, -f)
	await pframes(20)
	for x in _alive(int(p[0])):
		(x as Unit).command_attack(_alive(int(e[0]))[0], true, true, true)
	await pframes(240)
	var e_hp0: float = _hp(_alive(int(e[0])))
	var sc: Dictionary = {}
	for x2 in _alive(int(g[0])) + _alive(int(p[0])):
		sc[(x2 as Unit).get_instance_id()] = (x2 as Unit)._strike_count
	GameManager.squad_attack_squad(int(g[0]), int(e[0]), true)
	print("
── G. %s бьют в тыл красным, которые дерутся с нашими ──" % gkind)
	var dmg_g0: float = 0.0
	for s2 in range(20):
		await pframes(60)
		var ga: Array = _alive(int(g[0]))
		var ea: Array = _alive(int(e[0]))
		if s2 % 4 == 3:
			var gu: Unit = ga[0] if not ga.is_empty() else null
			var info := ""
			if gu != null:
				var tg = gu.attack_target
				info = "%s цель %s в %.1f м, досягаемость %.2f, удар готов через %.2f" % [Unit.State.keys()[gu.state], str(tg != null and is_instance_valid(tg)),
					gu.global_position.distance_to((tg as Node3D).global_position) if (tg != null and is_instance_valid(tg)) else -1.0, gu.reach(), gu._attack_timer]
			print("  t=%2d с: гоблинов %d, ударили за 4 с %s; наших ударили %s; красных %d (жизни −%.0f); гоблин[0]: %s" % [
				s2 + 1, ga.size(), _strikers(ga, sc), _strikers(_alive(int(p[0])), sc), ea.size(), e_hp0 - _hp(ea), info])
			sc.clear()
			for x3 in ga + _alive(int(p[0])):
				sc[(x3 as Unit).get_instance_id()] = (x3 as Unit)._strike_count
		if ea.is_empty():
			break
	_kill(_alive(int(p[0])) + _alive(int(e[0])) + _alive(int(g[0])))
	await pframes(30)
