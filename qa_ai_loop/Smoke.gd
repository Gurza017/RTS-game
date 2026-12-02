extends Node

## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: ДЛИННЫЙ ПРОГОН ПАРТИИ БЕЗ ИГРОКА (спринт 17)
## ═══════════════════════════════════════════════════════════════════════════
## Жалоба: «на 4:30-5:00 партия выдаёт Победу и закрывается». Зонд поднимает
## живую сцену Main (ИИ людей, орда, туман, HUD) и гонит её ускоренным
## временем до SMOKE_MIN минут игрового времени, печатая раз в минуту фазы
## обоих ИИ и численность сторон. Вердикт один: до срока конец партии не
## наступил (ни «Победа», ни «Поражение»). Игрок ничего не делает — его пять
## рабочих стоят; поражение по правилу «ни построек, ни бойцов» возможно,
## только если орда их вырежет, и это тоже сигнал: ранняя игра обязана быть
## мирной.
## Ускорение: time_scale × TICKS_MULT при physics_ticks_per_second × TICKS_MULT
## — дельта физического тика остаётся 1/60, ходов в секунду стены больше.
## Запуск: godot --headless --path . res://qa_ai_loop/Smoke.tscn [-- minutes=N]

const TICKS_MULT := 4
const _MainS := preload("res://scripts/Main.gd")
const _HQS := preload("res://scripts/ai/RedHQ.gd")
var SMOKE_MIN := 40.0

var main = null
var _last_min: int = -1
var _done := false
var _fail: int = 0
var _pass: int = 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("minutes="):
			SMOKE_MIN = float(s.substr(8))
	call_deferred("_run")
	get_tree().create_timer(3000.0, true, false, true).timeout.connect(func():
		print("  СТОРОЖ: зонд не завершился")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	_print_unstick_report()
	print("  АУДИТ КРАСНОГО: минут с нарушением 65 м %d, ближе всего склад/жила к крепости игрока %s м; отправок коробкой %d, из них стрелки впереди %d" % [
		_keep_viol, _fm(_keep_min), _box_lines, _box_bad])
	print("\n═════ ИТОГ qa_ai_loop/Smoke: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()

## Сводка застреваний и походов в замок (ТЗ 21.10.2026: A/B ручек аудита лога)
func _print_unstick_report() -> void:
	var kinds: Dictionary = {}
	var ds: Array = []
	var why: Dictionary = {}
	for e in GameManager.tm_events:
		var k: String = String((e as Array)[1])
		kinds[k] = int(kinds.get(k, 0)) + 1
		if k == "unstuck":
			var d: Dictionary = (e as Array)[2]
			why[String(d.get("why", ""))] = int(why.get(String(d.get("why", "")), 0)) + 1
			if d.has("d"):
				ds.append(float(d["d"]))
	ds.sort()
	var dline := "нет"
	if not ds.is_empty():
		var near := 0
		for x in ds:
			if float(x) < 2.0:
				near += 1
		dline = "медиана %.1f м, p90 %.1f м, ближе 2 м: %d из %d" % [
			float(ds[ds.size() / 2]), float(ds[int(ds.size() * 0.9)]), near, ds.size()]
	print("  ЗАСТРЕВАНИЯ: вызволений %d (%s), сдач %d, прибытий «упёрся» %d; до точки приказа: %s" % [
		Unit.unstuck_total, str(why), Unit.unstuck_giveups, Unit.stall_arrivals, dline])
	var per: Array = Unit.stall_by_unit.values()
	per.sort()
	if not per.is_empty():
		var over10 := 0
		for c in per:
			if int(c) > 10:
				over10 += 1
		print("  «УПЁРСЯ» ПО БОЙЦАМ: бойцов %d, медиана %d, p90 %d, худший %d, больше 10 раз: %d" % [
			per.size(), int(per[per.size() / 2]), int(per[int(per.size() * 0.9)]), int(per[-1]), over10])
		# Кто упирается чаще всех: род, сторона, точка, пост и проходим ли пост
		var keys: Array = Unit.stall_by_unit.keys()
		keys.sort_custom(func(a, b): return int(Unit.stall_by_unit[a]) > int(Unit.stall_by_unit[b]))
		for k in keys.slice(0, 6):
			var o = instance_from_id(int(k))
			if o == null or not is_instance_valid(o) or not (o is Unit):
				continue
			var u := o as Unit
			var pp: Vector3 = u.post_pos
			print("    упёрся %d раз: %s фр.%d отряд %d в (%.1f, %.1f), пост (%.1f, %.1f) проходим=%s клетка=%s" % [
				int(Unit.stall_by_unit[k]), u.stat_id, u.faction, u.squad_id, u.global_position.x,
				u.global_position.z, pp.x, pp.z, GameManager.is_passable(pp.x, pp.z), GameManager.army.nav_free(pp.x, pp.z)])
	print("  ЗАМОК: заявок %d, вошли %d, отмен %d; крепость пала %d, хижин %d" % [
		int(kinds.get("garrison_request", 0)), int(kinds.get("garrison_in", 0)),
		int(kinds.get("garrison_cancel", 0)), int(kinds.get("castle_fell", 0)), int(kinds.get("hut_fell", 0))])

## ── АУДИТ КРАСНОГО (ТЗ 28.11.2026, повторная проверка) ─────────────────────
## Раз в минуту: ближайшие к крепости игрока склад/стройка/жила рабочего/
## рабочий красного (правило ai_res_keepout — 65 м), форпосты у брода и
## рудников, рабочие у форпостов; при каждой отправке штаба — раскладка пачки
## (род, вперёд/вбок от центра пачки по курсу к цели)
var _keep_viol: int = 0
var _keep_min: float = INF
var _last_launch: int = -1
var _box_lines: int = 0
var _box_bad: int = 0

func _player_castle() -> Node3D:
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if is_instance_valid(b) and b is Castle and (b as Castle).is_stronghold():
			return b
	return null

func _red_audit(eai, m: int) -> void:
	var pc: Node3D = _player_castle()
	if pc == null:
		return
	var cp: Vector3 = pc.global_position
	var d_store := INF
	var d_site := INF
	var site_what := ""
	for grp in ["enemy_buildings", "construction_sites"]:
		for b in get_tree().get_nodes_in_group(grp):
			if not is_instance_valid(b) or not (b is Building) or (b as Building).faction != Constants.FACTION_ENEMY:
				continue
			var bid: String = (b as Building).building_id
			if b.get("target_id") != null:
				bid = String(b.get("target_id"))
			var d: float = Vector2(b.global_position.x - cp.x, b.global_position.z - cp.z).length()
			if bid == "storehouse":
				d_store = minf(d_store, d)
			if grp == "construction_sites" and d < d_site:
				d_site = d
				site_what = bid
	var d_node := INF
	var d_wk := INF
	var n_wk := 0
	for u in get_tree().get_nodes_in_group("enemy_units"):
		if not is_instance_valid(u) or not (u is Worker) or (u as Worker).is_dead():
			continue
		n_wk += 1
		var w := u as Worker
		d_wk = minf(d_wk, Vector2(w.global_position.x - cp.x, w.global_position.z - cp.z).length())
		var gt = w.gather_target
		if gt != null and is_instance_valid(gt):
			d_node = minf(d_node, Vector2(gt.global_position.x - cp.x, gt.global_position.z - cp.z).length())
	var lim: float = _MainS.AI_RES_KEEPOUT_M
	var bad: bool = d_store < lim or d_node < lim or (d_site < lim and site_what == "storehouse")
	if bad:
		_keep_viol += 1
	_keep_min = minf(_keep_min, minf(d_store, d_node))
	# Форпосты: вышки/бараки красного у брода и у рудников (≤ 30 м)
	var fp: Vector3 = main.ford_point() if main.has_method("ford_point") else Vector3.INF
	var at_ford := ""
	var nf_t := 0
	var nf_b := 0
	var nf_wk := 0
	var nm_t := 0
	for grp2 in ["enemy_buildings", "construction_sites"]:
		for b2 in get_tree().get_nodes_in_group(grp2):
			if not is_instance_valid(b2) or not (b2 is Building) or (b2 as Building).faction != Constants.FACTION_ENEMY:
				continue
			var bid2: String = (b2 as Building).building_id
			if b2.get("target_id") != null:
				bid2 = String(b2.get("target_id"))
			var p2: Vector3 = b2.global_position
			if fp != Vector3.INF and Vector2(p2.x - fp.x, p2.z - fp.z).length() <= 36.0:
				if bid2 == "tower": nf_t += 1
				if bid2 == "barracks": nf_b += 1
			if bid2 == "tower":
				for mn in get_tree().get_nodes_in_group("neutral_buildings") + get_tree().get_nodes_in_group("enemy_buildings"):
					if is_instance_valid(mn) and mn is Mine and Vector2(p2.x - mn.global_position.x, p2.z - mn.global_position.z).length() <= 30.0:
						nm_t += 1
						break
	if fp != Vector3.INF:
		for u2 in get_tree().get_nodes_in_group("enemy_units"):
			if is_instance_valid(u2) and u2 is Worker and not (u2 as Worker).is_dead() \
					and Vector2(u2.global_position.x - fp.x, u2.global_position.z - fp.z).length() <= 36.0:
				nf_wk += 1
		at_ford = "брод: вышек %d, бараков %d, рабочих рядом %d" % [nf_t, nf_b, nf_wk]
	var hq = eai.hq
	print("  [КРАСНЫЙ %2d мин] до крепости игрока: склад %s, стройка %s(%s), жила рабочего %s, ближайший рабочий %s м; рабочих %d%s · %s · вышек у рудников %d · форпостов штаба %d, отказы %s" % [
		m, _fm(d_store), _fm(d_site), site_what, _fm(d_node), _fm(d_wk), n_wk,
		" — НАРУШЕНИЕ 65 м" if bad else "", at_ford, nm_t,
		int(hq.outposts_started) if hq != null else -1, str(hq.outpost_skip) if hq != null else "-"])

func _fm(v: float) -> String:
	return "—" if v == INF else "%.0f" % v

func _box_audit(eai) -> void:
	var hq = eai.hq
	if hq == null or int(hq.launches) == _last_launch:
		return
	var prev: int = maxi(_last_launch, 0)
	_last_launch = int(hq.launches)
	var log: Array = hq.launch_log
	var fresh: int = mini(_last_launch - prev, log.size())
	for li in range(log.size() - fresh, log.size()):
		var e: Array = log[li]
		var to: Vector3 = e[1]
		var dest: Vector3 = e[2]
		var rows: Array = e[3]
		if rows.size() < 2:
			continue
		var right := Vector3(-to.z, 0.0, to.x)
		var parts: Array = []
		var melee_back := INF
		var other_front := -INF
		for r in rows:
			var d: Vector3 = (r[2] as Vector3) - dest
			d.y = 0.0
			var fwd: float = d.dot(to)
			parts.append("%s(%+.0f/%+.0f)" % [r[0], fwd, d.dot(right)])
			if int(r[1]) == 0:
				melee_back = minf(melee_back, fwd)
			elif int(r[1]) >= 3:
				other_front = maxf(other_front, fwd)
		# Коробка: стрелки/катапульты (ранг 3) не впереди самого заднего копья
		var ok: bool = melee_back == INF or other_front == -INF or other_front <= melee_back + 1.0
		_box_lines += 1
		if not ok:
			_box_bad += 1
		print("  [КОРОБКА] цель %d, отрядов %d (вперёд/вбок от точки, м): %s%s" % [int(e[0]), rows.size(), ", ".join(parts),
			"" if ok else " — СТРЕЛКИ ВПЕРЕДИ КОПИЙ"])

func _count(group: String) -> int:
	var n := 0
	for u in get_tree().get_nodes_in_group(group):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
			n += 1
	return n

func _bld(group: String) -> int:
	var n := 0
	for b in get_tree().get_nodes_in_group(group):
		if is_instance_valid(b) and b is Building and not (b as Building).is_dead():
			n += 1
	return n

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	Engine.physics_ticks_per_second = 60 * TICKS_MULT
	Engine.max_physics_steps_per_frame = 8 * TICKS_MULT
	Engine.time_scale = float(TICKS_MULT)
	print("  зонд: %.0f минут игрового времени, ускорение ×%d" % [SMOKE_MIN, TICKS_MULT])

func _process(_delta: float) -> void:
	if main == null or _done:
		return
	var clock: float = float(main._match_clock)
	var m: int = int(clock / 60.0)
	var ph: int = int(main._phase)
	if ph == main.Phase.VICTORY or ph == main.Phase.DEFEAT:
		var what: String = "ПОБЕДА" if ph == main.Phase.VICTORY else "ПОРАЖЕНИЕ"
		print("  КОНЕЦ ПАРТИИ: %s на %d:%02d" % [what, m, int(clock) % 60])
		verdict("S1 партия не кончается до %.0f-й минуты" % SMOKE_MIN, false,
			"%s на %.0f с" % [what, clock])
		_finish()
		return
	if m != _last_min:
		_last_min = m
		var gai = main.goblin_ai
		var eai = main.enemy_ai
		var gs: String = ""
		if gai != null:
			gs = "орда: фаза=%s отр=%d рейдов=%d/отх=%d вылазок=%d/укус=%d баз=%d" % [
				String(gai.phase), gai.squads.size(), gai.raids_launched, gai.raid_retreats,
				gai.scout_sorties, gai.scout_harasses, gai.known_bases.size()]
		var es: String = ""
		if eai != null:
			es = "ИИ: отр=%d башен=%d рудн=%d рейдов=%d/отх=%d" % [
				eai.squads.size(), eai._towers_count(), eai.mines_captured,
				eai.raids_launched, eai.raid_retreats]
		print("  [%2d мин] игрок: %d б/%d зд · ИИ: %d б/%d зд · орда: %d б · %s · %s" % [
			m, _count("player_units"), _bld("player_buildings"),
			_count("enemy_units"), _bld("enemy_buildings"), _count("goblin_units"), gs, es])
		if eai != null:
			_red_audit(eai, m)
	if main.enemy_ai != null:
		_box_audit(main.enemy_ai)
	if clock >= SMOKE_MIN * 60.0:
		verdict("S1 партия не кончается до %.0f-й минуты" % SMOKE_MIN, true,
			"фаза сцены %d" % ph)
		var eai2 = main.enemy_ai
		if eai2 != null:
			verdict("S2 у ИИ людей есть крепость и живые", _bld("enemy_buildings") > 0 and _count("enemy_units") > 0,
				"зданий %d, бойцов %d" % [_bld("enemy_buildings"), _count("enemy_units")])
		var gai2 = main.goblin_ai
		if gai2 != null:
			verdict("S3 орда жива", _count("goblin_units") > 0)
		_finish()
