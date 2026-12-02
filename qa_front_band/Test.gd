extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД «ЛЕНТА ФРОНТА», ЭТАП 1: РАСЧЁТ ФРОНТА В ЯДРЕ (проект 27.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Бойцы расставлены и ЗАМОРОЖЕНЫ (тик снят) — проверяется геометрия расчёта:
##   A. Копейщики 6×5 лицом к гоблинам вплотную: фронт есть, нормаль — на
##      врага, точка F между линиями; пояс удара — 2 ряда, подпор — 2, резерв — 1
##   B. Мечники: пояс удара — 1 ряд (решение владельца 27.11)
##   C. Отряд без контакта позади своего фронта — целиком резерв этого фронта
##   D. Отряд вдали от боя — вне ленты
##   E. Отряд в окружении — фронта нет, все в поясе удара
##   F. Строка, у которой чужой сбоку, — удар при любой глубине (фланг)
##   G. Выключенная ручка: расчёт не идёт; отладочная отрисовка строит отрезки
##   H. Цена расчёта
## Запуск: godot --headless --path . res://qa_front_band/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _Dbg := preload("res://scripts/fx/FrontBandDebug.gd")
const P := Constants.FACTION_PLAYER
const G := Constants.FACTION_GOBLIN

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(240.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 240 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_front_band: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

## Замороженный блок cols×rows: первый ряд в at, следующие — назад от course
func _block(kind: String, fac: int, at: Vector3, cols: int, rows: int, gap: float, course: Vector3) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var side := Vector3(course.z, 0.0, -course.x)
	var men: Array = []
	for i in range(cols * rows):
		var col: int = i % cols
		var row: int = i / cols
		var p := at + side * ((float(col) - float(cols - 1) * 0.5) * gap) - course * (float(row) * gap)
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = fac
		main.world_add(u)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.set_tick(false)
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return [sid, men]

## Сухая площадка без леса и чужих: x −45…+15, z −8…+92 от точки (стенд ставит окружение сам)
func _spot_ok(x: float, z: float) -> bool:
	var dx := -45.0
	while dx <= 15.0:
		var dz := -8.0
		while dz <= 92.0:
			if not GameManager.is_passable(x + dx, z + dz) or GameManager.army.forest_at(x + dx, z + dz):
				return false
			dz += 4.0
		dx += 4.0
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit:
			var q: Vector3 = (n as Unit).global_position
			if q.x > x - 75.0 and q.x < x + 45.0 and q.z > z - 38.0 and q.z < z + 122.0:
				return false
	return true

func _spot() -> Vector3:
	var hx: float = main.MAP_CLAMP_X - 60.0
	var hz: float = main.MAP_CLAMP_Z - 110.0
	var x := -hx
	while x <= hx:
		var z := -hz
		while z <= hz:
			if _spot_ok(x, z):
				return Vector3(x, 0.0, z)
			z += 12.0
		x += 12.0
	print("  ВНИМАНИЕ: чистой площадки нет — беру центр карты")
	return Vector3.ZERO

func _rec(sid: int) -> PackedFloat32Array:
	var r: PackedFloat32Array = GameManager.front_recs
	var q := 0
	while q + 14 < r.size():
		if int(r[q]) == sid:
			return r.slice(q, q + 12)
		q += 15
	return PackedFloat32Array()

## Пояса бойцов блока по рядам: [[удар, подпор, резерв, вне], …]
func _bands_by_row(men: Array, cols: int) -> Array:
	var out: Array = []
	for i in range(men.size()):
		var row: int = i / cols
		while out.size() <= row:
			out.append([0, 0, 0, 0])
		var b: int = GameManager.army.front_band_of((men[i] as Unit)._soa)
		out[row][[3, 0, 1, 2][b]] += 1
	return out

func _kill(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e12)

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
	# Всё живое партии — без тика и в угол: чужие рядом сдвинули бы фронт
	for n2 in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n2) and n2 is Unit and not (n2 as Unit).is_dead():
			(n2 as Unit).set_tick(false)
	# Площадка — в поле карты (ячейка сетки ядра остаётся игровой)
	var o: Vector3 = _spot()
	print("  площадка: (%.0f, %.0f)" % [o.x, o.z])
	var px := Vector3(1.0, 0.0, 0.0)
	var gs: float = GameManager.front_row_gap("spearman")
	var gw: float = GameManager.front_row_gap("warrior")
	var gg: float = GameManager.front_row_gap("goblin_spearman")
	print("  шаг рядов: копья %.2f, мечи %.2f, гоблины %.2f; глубина удара: копья %.2f м (%d ряда), мечи %.2f м (%d ряд), кабаны %d ряда" % [
		gs, gw, gg, GameManager.front_strike_depth("spearman"), GameManager.front_strike_rows("spearman"),
		GameManager.front_strike_depth("warrior"), GameManager.front_strike_rows("warrior"),
		GameManager.front_strike_rows("goblin_rider")])

	# ── G0. Ручка выключена — расчёт не идёт ────────────────────────────────
	_Opt.front_band = false
	# Удержание (включено по умолчанию с 28.11.2026) само запускает расчёт
	var hold0: bool = _Opt.front_band_hold
	_Opt.front_band_hold = false
	var sp: Array = _block("spearman", P, o, 6, 5, gs, px)
	var gb: Array = _block("goblin_spearman", G, o + px * 1.2, 6, 4, gg, -px)
	var p0: int = GameManager.front_passes
	await pframes(40)
	verdict("G1 ручки front_band и front_band_hold выключены — проходов расчёта нет", GameManager.front_passes == p0,
		"%d → %d" % [p0, GameManager.front_passes])
	_Opt.front_band_hold = hold0

	# ── A. Копейщики против гоблинов ───────────────────────────────────────
	print("\n── A. Копейщики 6×5 против гоблинов, 1.2 м между линиями ──")
	_Opt.front_band = true
	await pframes(40)
	verdict("A0 расчёт идёт (4 раза в секунду)", GameManager.front_passes > p0, "%d проходов" % (GameManager.front_passes - p0))
	var r: PackedFloat32Array = _rec(int(sp[0]))
	verdict("A1 у отряда копейщиков есть свой фронт", r.size() == 12 and int(r[11]) == 0, str(r))
	if r.size() == 12:
		verdict("A2 нормаль фронта смотрит на врага (+X)", r[4] > 0.95, "n = (%.2f, %.2f)" % [r[4], r[5]])
		verdict("A3 точка F — между линиями", r[2] > o.x and r[2] < o.x + 1.2, "F.x − первый ряд = %.2f м" % (r[2] - o.x))
		verdict("A4 полуширина фронта — около половины шеренги", absf(r[6] - 2.5 * gs) < 1.0, "%.2f м при шеренге %.2f" % [r[6], 5.0 * gs])
	var br: Array = _bands_by_row(sp[1], 6)
	print("  копья по рядам [удар, подпор, резерв, вне]: %s" % str(br))
	verdict("A5 пояс удара — ровно ряды 0 и 1 (копья, 2 ряда)", br[0][0] == 6 and br[1][0] == 6 and br[2][0] == 0, str(br))
	verdict("A6 подпор — ряды 2 и 3", br[2][1] == 6 and br[3][1] == 6, str(br))
	verdict("A7 резерв — ряд 4", br[4][2] == 6, str(br))
	var gr: PackedFloat32Array = _rec(int(gb[0]))
	verdict("A8 у гоблинов свой фронт, нормаль встречная (−X)", gr.size() == 12 and gr[4] < -0.95, str(gr))
	var gbr: Array = _bands_by_row(gb[1], 6)
	verdict("A9 гоблины-копейщики: удар — ряды 0 и 1", gbr[0][0] == 6 and gbr[1][0] == 6 and gbr[2][0] == 0, str(gbr))

	# ── C. Вторая линия без контакта — резерв союзного фронта ───────────────
	print("\n── C. Отряд позади своего фронта и отряд вдали ──")
	var back: Array = _block("spearman", P, o - px * 7.0, 6, 2, gs, px)
	var far: Array = _block("spearman", P, o + Vector3(-40.0, 0.0, 60.0), 6, 2, gs, px)
	await pframes(30)
	var rb: PackedFloat32Array = _rec(int(back[0]))
	verdict("C1 отряд без контакта позади фронта — запись «резерв чужого фронта»", rb.size() == 12 and int(rb[11]) == 2, str(rb))
	var bb: Array = _bands_by_row(back[1], 6)
	verdict("C2 все его бойцы — резерв", bb[0][2] == 6 and bb[1][2] == 6, str(bb))
	var d0: float = GameManager.army.call("front_band_of", (back[1][0] as Unit)._soa)
	verdict("D1 отряд вдали от боя — вне ленты", _rec(int(far[0])).is_empty() and _bands_by_row(far[1], 6)[0][3] == 6, str(d0))
	_kill(sp[1]); _kill(gb[1]); _kill(back[1]); _kill(far[1])
	await pframes(10)

	# ── B. Мечники: один ряд ────────────────────────────────────────────────
	print("\n── B. Мечники 6×4 против гоблинов ──")
	var o2 := o + Vector3(0.0, 0.0, 40.0)
	var wr: Array = _block("warrior", P, o2, 6, 4, gw, px)
	var gb2: Array = _block("goblin_spearman", G, o2 + px * 1.2, 6, 3, gg, -px)
	await pframes(30)
	var wb: Array = _bands_by_row(wr[1], 6)
	print("  мечи по рядам [удар, подпор, резерв, вне]: %s" % str(wb))
	verdict("B1 пояс удара мечников — только ряд 0", wb[0][0] == 6 and wb[1][0] == 0, str(wb))
	verdict("B2 ряд 1 — подпор", wb[1][1] == 6, str(wb))

	# ── F. Враг сбоку: крайняя колонка — удар при любой глубине ─────────────
	print("\n── F. Чужой сбоку от заднего ряда ──")
	var last: Unit = wr[1][18] as Unit      # ряд 3, колонка 0
	var side := Vector3(px.z, 0.0, -px.x)
	var flank: Array = _block("goblin_spearman", G, last.global_position + side * -1.1, 1, 1, gg, side)
	await pframes(30)
	var fb: int = GameManager.army.front_band_of(last._soa)
	verdict("F1 боец заднего ряда с чужим сбоку — в поясе удара", fb == 1, "пояс %d" % fb)
	var inner: int = GameManager.army.front_band_of((wr[1][21] as Unit)._soa)
	verdict("F2 его сосед через две колонки остался в тылу", inner != 1, "пояс %d" % inner)
	_kill(wr[1]); _kill(gb2[1]); _kill(flank[1])
	await pframes(10)

	# ── E. Окружение ────────────────────────────────────────────────────────
	print("\n── E. Отряд в окружении ──")
	var o3 := o + Vector3(0.0, 0.0, 80.0)
	var ring_c: Array = _block("warrior", P, o3, 3, 3, gw, px)
	var foes: Array = []
	for k in range(4):
		var dir := Vector3([1.0, -1.0, 0.0, 0.0][k], 0.0, [0.0, 0.0, 1.0, -1.0][k])
		var centre := o3 - px * gw      # середина блока 3×3
		foes.append(_block("goblin_spearman", G, centre + dir * (gw + 1.2), 3, 1, gw, -dir))
	await pframes(30)
	var re: PackedFloat32Array = _rec(int(ring_c[0]))
	verdict("E1 окружённый отряд: фронта нет (признак «окружён»)", re.size() == 12 and int(re[11]) == 1, str(re))
	var eb: Array = _bands_by_row(ring_c[1], 3)
	verdict("E2 все его бойцы — в поясе удара", eb[0][0] == 3 and eb[1][0] == 3 and eb[2][0] == 3, str(eb))

	# ── G. Отладочная отрисовка ─────────────────────────────────────────────
	print("\n── G. Отладочная отрисовка ──")
	var dbg = _Dbg.new()
	main.world_add(dbg)
	_Opt.front_band_debug = true
	await get_tree().process_frame
	await pframes(20)
	await get_tree().process_frame
	verdict("G2 отрисовка построила отрезки (ромбы поясов и метки фронта)", int(dbg.lines_drawn) >= 4 * 9, "%d отрезков" % int(dbg.lines_drawn))
	_Opt.front_band_debug = false
	await get_tree().process_frame
	await get_tree().process_frame
	verdict("G3 выключили — отрисовка скрыта", not dbg.visible)

	# ── H. Цена ─────────────────────────────────────────────────────────────
	var st: PackedFloat32Array = GameManager.army.front_stat()
	var per: float = st[5] / maxf(st[6], 1.0)
	print("  расчёт фронта: %.0f мкс за цикл, %d циклов, худший кадр %.0f мкс" % [per, int(st[6]), st[7]])
	verdict("H1 цикл расчёта (вся партия на карте, 15 кадров) < 600 мкс", per < 600.0, "%.0f мкс, худший кадр %.0f (с прогревом)" % [per, st[7]])
	_Opt.front_band = false
	_finish()
