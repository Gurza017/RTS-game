extends "res://qa_lib/Base.gd"
## МАТРИЦА 21.12.2026, правка 1: СВИНОВСАДНИКИ НЕ ИДУТ РУЧЬЁМ ПО ДОРОЖКЕ МЕЖДУ
## ДВУМЯ ОТРЯДАМИ КОПЕЙЩИКОВ (скриншоты 20.12). Сцена по скриншоту: отряды-колонны
## копейщиков игрока (cols x rows) бок о бок, дорожки gap м между ними идут вдоль
## пути всадников, позади лучники; на них — n свиновсадников отрядами по 30.
## Случаи (case=): idle — копья стоят; adv — копья сами идут навстречу приказом
## [A] (канал бага: идущий копейщик не «упёрт», правило cav_gap_stop молчит);
## fight — копья уже рубятся с гоблинами-копейщиками.
## Привод (drive=): cmd — командир конницы орды (по умолчанию), march — голый
## приказ хода, как у штаба орды, plain — приказ атаки на лучников.
## Мерится путь каждого всадника ВГЛУБЬ по дорожке между живыми отрядами:
## «ручеёк» — проехавшие >= STREAM_M. Без правки ручеёк есть не в каждом прогоне
## (2 из 4: 4 и 10 всадников), с правкой — 0 из 4; поэтому вердикт по ручью
## ставится только при включённой ручке, а A/B читать по строке «РУЧЕЁК» серией.
## A/B: knob=cav_gap_engage:0.
## godot --headless --path . res://qa_m20_01_rider_seep/Test.tscn -- nowait=1 [case=idle,adv] [n=150] [gap=1.6] [cols=4 rows=15 squads=4] [sec=35] [probe=1]
const G: int = Constants.FACTION_GOBLIN
const SP := 0.58
## Всадник, проехавший по дорожке между отрядами столько метров, — «ручеёк»
const STREAM_M := 4.0

var _args: Dictionary = {}
var _last_sid: int = 0

func _init() -> void:
	STAND = "qa_m20_01_rider_seep"
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]

func _alive(us: Array) -> Array:
	var out: Array = []
	for u in us:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

## Отряд блоком: фронт к −X (первая шеренга на at.x, ряды уходят в +X), по Z — от at.z
func _block(kind: String, fac: int, at: Vector3, n: int, cols: int, sp: float, face: float = -1.0) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	var slots: Array = []
	for i in range(n):
		var p := at + Vector3(-face * float(i / cols) * sp, 0.0, float(i % cols) * sp)
		var u: Unit = _unit(kind, fac, p)
		u.post_pos = u.global_position
		u._facing = Vector3(face, 0, 0)
		GameManager.add_to_squad(sid, u)
		men.append(u)
		slots.append(u.global_position)
	GameManager.squad_set_formation(sid, slots, Vector3(face, 0, 0), false)
	return [sid, men]

func _wipe() -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n != null and is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).take_damage(1e12)
	await frames(8)

func _case(kind: String, gap: float, origin: Vector3) -> Dictionary:
	await _wipe()
	# Сцена по скриншоту 20.12: отряды-колонны (cols x rows) бок о бок, между ними
	# дорожки шириной gap, идущие ВДОЛЬ пути всадников; середина строя — zc
	var cols: int = int(_args.get("cols", "4"))
	var rows: int = int(_args.get("rows", "15"))
	var nsq: int = int(_args.get("squads", "4"))
	var w: float = float(cols - 1) * SP
	var depth: float = float(rows - 1) * SP
	var x0: float = origin.x
	var zc: float = origin.z
	var span: float = float(nsq) * w + float(nsq - 1) * gap
	var spears: Array = []
	var sq_men: Array = []
	var a: Array = []
	var b: Array = []
	for k0 in range(nsq):
		var z1: float = zc - span * 0.5 + float(k0) * (w + gap)
		var s1: Array = _block("spearman", P, Vector3(x0, 0, z1), cols * rows, cols, SP)
		if k0 == 0: a = s1
		if k0 == nsq - 1: b = s1
		spears.append_array(s1[1])
		sq_men.append(s1[1])
	var arch: Array = _block("archer", P, Vector3(x0 + depth + 14.0, 0, zc - 4.0), 30, 15, SP)
	for u in arch[1]:
		(u as Unit).set_stance("hold")      # лучники — приманка: стоят и не стреляют роем вперёд
	await frames(6)
	var foes: Array = []
	if kind == "fight":
		for k in range(2):
			var fz: float = (zc - span * 0.5) if k == 0 else (zc + span * 0.5 - 5.4)
			var gs: Array = _block("goblin_spearman", G, Vector3(x0 - 9.0, 0, fz), 40, 10, 0.6, 1.0)
			foes.append_array(gs[1])
			GameManager.squad_attack_squad(int(gs[0]), int(a[0]) if k == 0 else int(b[0]), true)
		await gsec(7.0)
	# Всадники: 30 в три шеренги, напротив зазора, в 38 м
	# n — сколько всадников (масса волны: на скриншоте их сотни), отрядами по 30
	var rn: int = int(_args.get("n", "150"))
	var rw: float = 9.0 * 0.9
	var riders: Array = []
	var rd: Array = []
	for ri in range(maxi(rn / 30, 1)):
		rd = _block("goblin_rider", G, Vector3(x0 - 38.0 - float(ri) * 3.6, 0, zc - rw * 0.5), 30, 10, 0.9, 1.0)
		riders.append_array(rd[1])
	await frames(4)
	# Приказ — как у волны орды: марш в точку за линией, цель выбирает сам
	# командир конницы (CavalryCommander: вес лучника выше копейщика)
	if String(_args.get("drive", "cmd")) != "plain":
		for r0 in riders:
			(r0 as Unit).command_move(Vector3(x0 + 70.0, 0, zc))
	else:
		for r1 in riders:
			GameManager.squad_attack_squad((r1 as Unit).squad_id, int(arch[0]), true) if (r1 as Unit).squad_id != _last_sid else null
			_last_sid = (r1 as Unit).squad_id
	if kind == "adv":
		await gsec(1.5)
		# Копья идут навстречу приказом [A] — как армия игрока на скриншотах
		_select(_alive(spears))
		await pf(1)
		main.selection_manager.order_at_world(Vector3(x0 - 45.0, 0, zc), true)
		while not main.selection_manager._order_q.is_empty():
			await pf(1)
	var c0: Array = [Unit.cav_runs, Unit.cav_plows, Unit.cav_gap_stops]
	var eng0: int = Unit.cav_gap_engages
	var seen: Dictionary = {}       # всадник → способ, которым он оказался за линией
	var how: Dictionary = {}
	var in_gap_max := 0
	var last_x: Dictionary = {}
	var lane_run: Dictionary = {}       # всадник → метров проехал вглубь по дорожке
	var gap_travel := 0.0
	var line_abs: float = x0 + depth + 3.0
	var deep_max := 0.0
	var inside_seen: Dictionary = {}    # всадник глубже третьей шеренги первого отряда
	var how_in: Dictionary = {}
	var behind_max := 0
	var spear0: int = spears.size()
	var t0: float = Unit.game_sec
	var sec: float = float(_args.get("sec", "35"))
	var probe: bool = _args.has("probe")
	var next_print: float = 0.0
	var contact_t := -1.0
	while Unit.game_sec - t0 < sec:
		await frames(3)
		var rs: Array = _alive(riders)
		if rs.is_empty():
			break
		# Линия копий едет вместе с ними (adv): передняя и задняя кромки по живым
		var sa: Array = _alive(spears)
		if sa.size() < spear0 / 4:
			break                       # копий почти нет — это уже не «щель между отрядами»
		var xs: Array = []
		for u in sa:
			xs.append((u as Unit).global_position.x)
		xs.sort()
		var front: float = xs[xs.size() / 10]
		var rear: float = xs[xs.size() * 9 / 10]
		var in_gap := 0
		var behind := 0
		# Дорожки — по живым: между краем одного отряда и краем соседнего
		var lanes: Array = []
		for li in range(nsq - 1):
			var m1: Array = _alive(sq_men[li])
			var m2: Array = _alive(sq_men[li + 1])
			if m1.size() < 8 or m2.size() < 8:
				continue
			var zs1: Array = []
			var zs2: Array = []
			var xl: Array = []
			for q1 in m1:
				zs1.append((q1 as Unit).global_position.z)
				xl.append((q1 as Unit).global_position.x)
			for q2 in m2:
				zs2.append((q2 as Unit).global_position.z)
				xl.append((q2 as Unit).global_position.x)
			zs1.sort(); zs2.sort(); xl.sort()
			var e1: float = zs1[zs1.size() * 9 / 10]
			var e2: float = zs2[zs2.size() / 10]
			if e2 - e1 < 0.3 or e2 - e1 > 6.0:
				continue
			lanes.append([e1, e2, float(xl[xl.size() / 10]), float(xl[xl.size() * 9 / 10])])
		var st: Dictionary = {}
		for r in rs:
			var ru := r as Unit
			var p: Vector3 = ru.global_position
			if p.x > front - 1.5 and contact_t < 0.0:
				contact_t = Unit.game_sec - t0
			var in_lane: bool = false
			for ln in lanes:
				if p.z > float(ln[0]) - 0.2 and p.z < float(ln[1]) + 0.2 and p.x > float(ln[2]) + 0.6 and p.x < float(ln[3]) + 0.5:
					in_lane = true
					break
			if in_lane:
				in_gap += 1
			deep_max = maxf(deep_max, p.x - front)
			if p.x > front + 1.6 and not inside_seen.has(ru):
				inside_seen[ru] = true
				var mi: String = "прорыв" if ru.in_breakthrough() else ("расталкивание" if ru._plowing else ("ход" if ru.state == Unit.State.MOVING else "бой/иное"))
				how_in[mi] = int(how_in.get(mi, 0)) + 1
			# Собственный путь всадника в глубину (+X), пока он в зазоре между живыми строями
			var px: float = float(last_x.get(ru, p.x))
			last_x[ru] = p.x
			if in_lane and p.x > px:
				gap_travel += p.x - px
				lane_run[ru] = float(lane_run.get(ru, 0.0)) + (p.x - px)
			# За линию — по неподвижной отметке: позади места, где стоял строй (к лучникам)
			if p.x > line_abs:
				behind += 1
				if not seen.has(ru):
					var m: String = "прорыв" if ru.in_breakthrough() else ("расталкивание" if ru._plowing else ("ход" if ru.state == Unit.State.MOVING else "бой/иное"))
					m += " по щели" if float(lane_run.get(ru, 0.0)) > 2.0 else " сквозь строй"
					seen[ru] = m
					how[m] = int(how.get(m, 0)) + 1
			var sk: String = str(ru.state) + ("T" if ru.in_breakthrough() else "") + ("P" if ru._plowing else "")
			st[sk] = int(st.get(sk, 0)) + 1
		in_gap_max = maxi(in_gap_max, in_gap)
		behind_max = maxi(behind_max, behind)
		if probe and Unit.game_sec - t0 >= next_print:
			next_print += 1.0
			print("    t=%4.1f всадников %2d, в щели %2d, за линией %2d (всего побывало %2d), копий %3d; состояния %s" % [
				Unit.game_sec - t0, rs.size(), in_gap, behind, seen.size(), sa.size(), str(st)])
	var stream := 0
	var run_max := 0.0
	for rk in lane_run:
		run_max = maxf(run_max, float(lane_run[rk]))
		if float(lane_run[rk]) >= STREAM_M:
			stream += 1
	var res := {
		"stream": stream, "run_max": run_max,
		"case": kind, "gap_travel": gap_travel, "inside": inside_seen.size(), "seeped": seen.size(), "behind_max": behind_max, "in_gap_max": in_gap_max, "how": how,
		"riders_left": _alive(riders).size(), "spears_left": _alive(spears).size(), "arch_left": _alive(arch[1]).size(),
		"runs": Unit.cav_runs - int(c0[0]), "plows": Unit.cav_plows - int(c0[1]), "gap_stops": Unit.cav_gap_stops - int(c0[2]),
		"contact": contact_t,
	}
	print("  РУЧЕЁК %s: по дорожке между отрядами проехали ≥ %.0f м — %d всадников (наибольший путь %.1f м, сумма %.1f м); стопов у щели %d, боёв в щели %d" % [
		kind, STREAM_M, stream, run_max, gap_travel, Unit.cav_gap_stops - int(c0[2]), Unit.cav_gap_engages - eng0])
	print("  ГЛУБИНА %s: глубже третьей шеренги зашло %d из 30 (способы %s), наибольшая глубина %.1f м; путь всадников вглубь по зазору %.1f м" % [kind, inside_seen.size(), str(how_in), deep_max, gap_travel])
	print("  СЛУЧАЙ %s (зазор %.1f м): за линию прошло %d (разом до %d), в щели разом до %d; способы %s; осталось всадников %d, копий %d/%d, лучников %d из 30; прорывов %d, расталкиваний %d, стопов у щели %d; контакт на %.1f с" % [
		kind, gap, res["seeped"], behind_max, in_gap_max, str(how), res["riders_left"], res["spears_left"], spear0, res["arch_left"],
		res["runs"], res["plows"], res["gap_stops"], contact_t])
	return res

func _cases() -> void:
	GameManager.truce_override = 0
	var origin: Vector3 = flat_spot(110.0, 60.0) + Vector3(60, 0, 30)
	main._clear_area_of_resources(origin, 80.0)
	var cc: Variant = main.get("cav_commander")
	if cc != null and is_instance_valid(cc) and String(_args.get("drive", "cmd")) == "cmd":
		(cc as Node).set_process(true)
	var gap: float = float(_args.get("gap", "1.6"))
	var cases: PackedStringArray = String(_args.get("case", "idle,adv")).split(",")
	var lim: int = int(_args.get("lim", "3"))
	for c in cases:
		var r: Dictionary = await _case(c, gap, origin)
		if _Opt.cav_gap_engage:
			verdict("%s: ручейка по дорожке между отрядами нет (никто не проехал %.0f м)" % [c, STREAM_M], int(r["stream"]) == 0,
				"проехало %d, наибольший путь %.1f м" % [int(r["stream"]), float(r["run_max"])])
		verdict("%s: за линию копий прошло не больше %d всадников" % [c, lim], int(r["seeped"]) <= lim,
			"прошло %d, способы %s" % [int(r["seeped"]), str(r["how"])])
		verdict("%s: всадники дошли до контакта (сцена честная)" % c, float(r["contact"]) >= 0.0, "контакт на %.1f с" % float(r["contact"]))
