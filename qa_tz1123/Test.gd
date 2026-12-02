extends Node

## СТЕНД: ТЗ 23.11.2026 (UI-пакет)
##   A — кнопка «Tab»: на рабочих (5 стартовых) её нет вовсе; 1 отряд + рабочие —
##       нет; 2+ боевых отряда — есть и мигает до первого Tab;
##   B — карточка ресурса: ЛКМ по куче / дереву открывает её, процент остатка
##       («75%» цветом, «25%» серым), число рабочих на ресурсе, приток в минуту;
##   C — «рабочие без дела» из факта: стоящий с грузом после хода — в счётчике,
##       работающий — нет;
##   D — кнопки строя [1]/[2]/[3] над мини-картой сразу перестраивают выделенные
##       отряды на месте (без ПКМ): [2] — два эшелона (deep_row_counts), [1] —
##       одна линия блоков, [3] — эшелон рода, стоящего первым в расстановке.
##       Кнопки действуют только при 2+ боевых отрядах (D1-D1г, A/B по
##       form_button_apply_now): без выделения и при одном отряде — ничего.
##   E — клавиши 1/2/3 настоящим вводом (push_input) вне растяга ПКМ —
##       контрольные группы: вызывают группу и НЕ перестраивают; Ctrl+2
##       сохраняет группу.
## Запуск: godot --headless --path . res://qa_tz1123/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")
const _Forms := preload("res://scripts/Formations.gd")

var main = null
var sm = null
var hud = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(300.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
		_finish())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func wait_ms(ms: int) -> void:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await get_tree().process_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_tz1123: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _squad(uid: String, at: Vector3, n: int) -> Array:
	var sid: int = GameManager.new_squad(Constants.FACTION_PLAYER, uid)
	var men: Array = []
	for i in range(n):
		var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
		u.faction = Constants.FACTION_PLAYER
		main.world_add(u)
		var p := at + Vector3(float(i % 5) * 0.7, 0.0, float(i / 5) * 0.7)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _select(list: Array) -> void:
	sm.select_units([])
	await frames(2)
	sm.select_units(list)
	await frames(4)
	await wait_ms(300)     # кэш «Tab что-то делает» — раз в 250 мс

func _tab_visible() -> bool:
	var tb = hud._tab_btn
	return tb != null and is_instance_valid(tb) and tb.visible

func _panel_click(cell: int) -> void:
	var fp = main.minimap.formation_panel
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = fp._cell_rect(cell).get_center()
	fp._gui_input(ev)

func _player_workers() -> Array:
	var out: Array = []
	for w in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_PLAYER)):
		if w is Worker and not (w as Worker).is_dead():
			out.append(w)
	return out

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	await pframes(30)
	sm = main.selection_manager
	hud = main.hud
	await _block_a()
	await _block_b()
	await _block_c()
	await _block_d()
	await _block_e()
	_finish()

# ── A. КНОПКА TAB ────────────────────────────────────────────────────────────
var _base: Vector3
var _sp: Array = []
func _block_a() -> void:
	print("\n═════ A. КНОПКА «TAB» ТОЛЬКО НА 2+ БОЕВЫХ ОТРЯДАХ ═════")
	var ws: Array = _player_workers()
	hud._tab_used = false
	await _select(ws)
	verdict("A1 выделены стартовые рабочие (%d) — кнопки «Tab» нет" % ws.size(),
		ws.size() >= 2 and sm.selected_units.size() == ws.size() and not _tab_visible(),
		"выделено %d, кнопка %s" % [sm.selected_units.size(), _tab_visible()])
	var tb0 = hud._tab_btn
	var glow0: bool = tb0 != null and is_instance_valid(tb0) and tb0.visible
	verdict("A2 на рабочих нет и свечения (узел не показан)", not glow0)
	_base = main.PLAYER_BASE_ANCHOR + Vector3(30.0, 0.0, 30.0)
	main._clear_area_of_resources(_base, 40.0)
	for i in range(6):
		_sp.append(_squad("spearman", _base + Vector3(float(i % 3) * 8.0 - 8.0, 0, float(i / 3) * 6.0), 15))
	await pframes(4)
	for s in _sp:
		for u in s:
			(u as Unit).set_tick(false)
	await _select((_sp[0] as Array) + ws)
	verdict("A3 один боевой отряд + рабочие — кнопки «Tab» нет", not _tab_visible())
	await _select((_sp[0] as Array) + (_sp[1] as Array))
	verdict("A4 два боевых отряда — кнопка «Tab» видна", _tab_visible())
	var best := 0
	for _i in range(60):
		await get_tree().process_frame
		var sb: StyleBoxFlat = hud._tab_btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb != null:
			best = maxi(best, sb.shadow_size)
	verdict("A5 до первого Tab кнопка мигает", best >= 6, "тень %d" % best)

# ── B. КАРТОЧКА РЕСУРСА ──────────────────────────────────────────────────────
func _block_b() -> void:
	print("\n═════ B. КАРТОЧКА РЕСУРСА ═════")
	var gold: ResourceNode = null
	var tree: ResourceNode = null
	for n in get_tree().get_nodes_in_group("resource_nodes"):
		var rn := n as ResourceNode
		if rn == null or not rn.is_gatherable():
			continue
		if gold == null and rn._mine != null and rn.resource_type == Constants.RESOURCE_GOLD:
			gold = rn
		if tree == null and rn._mine == null and rn.resource_type == Constants.RESOURCE_WOOD:
			tree = rn
	verdict("B0 на карте есть золотая жила и дерево", gold != null and tree != null)
	if gold == null or tree == null:
		return
	# Клик по куче настоящим разбором ЛКМ (эллипс кучи, как у приказа добычи)
	sm.select_units([])
	await frames(2)
	var cam: Camera3D = sm.camera
	if cam is RTSCamera:
		(cam as RTSCamera).pan_to(gold._mine.center)
	await frames(40)
	main.set_process(false)
	cam.set_process(false)
	var gc: Vector3 = gold._mine.center
	gc.y = GameManager.get_terrain_height(gc.x, gc.z)
	var sp: Vector2 = cam.unproject_position(gc)
	var n0: int = sm.res_info_clicks
	sm._handle_single_click(sp, false)
	await frames(2)
	verdict("B1 ЛКМ по куче золота открыл карточку ресурса", sm.res_info_clicks == n0 + 1 and hud.resource_info_visible(),
		"кликов %d → %d, видна %s, точка %s" % [n0, sm.res_info_clicks, hud.resource_info_visible(), sp])
	main.set_process(true)
	cam.set_process(true)
	var p = hud._res_info
	if p == null or not hud.resource_info_visible():
		hud.show_resource_info(gold)
		p = hud._res_info
	verdict("B2 заголовок «Золотая жила», иконка есть", p._title.text == "Золотая жила" and p._icon.texture != null,
		"«%s»" % p._title.text)
	verdict("B3 карточка — интерфейс (клик не уходит в мир)", hud._focus_panels().has(p))
	# Выработать четверть: шкала 75% / 25%
	var mine = gold._mine
	mine.extract(float(mine.stock) - float(mine.max_stock) * 0.75)
	p.refresh()
	verdict("B4 остаток 75%: закрашено «75%», серым «25%», сырых чисел нет",
		p._fill_lbl.text == "75%" and p._spent_lbl.text == "25%"
		and absf(p._fill.custom_minimum_size.x / p.BAR_W - 0.75) < 0.02,
		"«%s» / «%s», доля %.3f" % [p._fill_lbl.text, p._spent_lbl.text, p.last_frac])
	# РАЗВОРОТ ТЗ 25.11.2026 (вечер), п. 8: остаток жёлтым, выработанное синим
	if _Opt.res_bar_yellow_blue:
		verdict("B5 остаток жёлтый, выработанная часть синяя", p._spent.color.is_equal_approx(p.SPENT_BLUE) and p._fill.color.is_equal_approx(p.LEFT_COL))
	else:
		verdict("B5 выработанная часть серая", p._spent.color.is_equal_approx(p.SPENT_COL))
	verdict("B6 без рабочих: «Рабочих: 0», «+0 / мин»", p._workers_lbl.text == "Рабочих: 0" and p._rate_lbl.text == "+0 / мин",
		"«%s» «%s»" % [p._workers_lbl.text, p._rate_lbl.text])
	var ws: Array = _player_workers()
	var sent: Array = ws.slice(0, mini(2, ws.size()))
	for w in sent:
		(w as Worker).command_gather(gold)
	await pframes(10)
	p.refresh()
	verdict("B7 двое на жиле: «Рабочих: 2», приток > 0 в минуту", p.last_workers == sent.size() and sent.size() == 2
		and p.last_rate_min > 0.0 and p._rate_lbl.text.begins_with("+"),
		"«%s» «%s»" % [p._workers_lbl.text, p._rate_lbl.text])
	# Дерево — своя карточка
	hud.show_resource_info(tree)
	verdict("B8 дерево: заголовок «Дерево», 100%", p._title.text == "Дерево" and p._fill_lbl.text == "100%"
		and not p._spent.visible, "«%s» «%s»" % [p._title.text, p._fill_lbl.text])
	# Новое выделение закрывает карточку
	sm.select_units([ws[0]])
	await frames(2)
	verdict("B9 выделение бойца/рабочего закрыло карточку", not hud.resource_info_visible())
	sm.select_units([])
	await frames(2)

# ── C. БЕЗДЕЛЬНИКИ ИЗ ФАКТА ──────────────────────────────────────────────────
func _block_c() -> void:
	print("\n═════ C. «РАБОЧИЕ БЕЗ ДЕЛА» ИЗ ФАКТА ═════")
	var ws: Array = _player_workers()
	if ws.size() < 4:
		verdict("C0 рабочих хватает", false, "%d" % ws.size())
		return
	var w: Worker = ws[3]
	w.carrying_amount = 10.0
	w.carrying_type = Constants.RESOURCE_WOOD
	var dst: Vector3 = w.global_position + Vector3(3.0, 0.0, 0.0)
	w.command_move(dst, false, Vector3.ZERO, false, true)
	var ok := false
	for _i in range(400):
		await get_tree().physics_frame
		if w.state == Unit.State.IDLE:
			ok = true
			break
	await frames(2)
	verdict("C1 рабочий с грузом дошёл по приказу и стоит (IDLE, груз 10)", ok and w.carrying_amount > 0.0,
		"состояние %d, груз %.1f" % [w.state, w.carrying_amount])
	verdict("C2 он в счётчике «без дела» (прежнее условие его выбрасывало: груз > 0)",
		hud._idle_workers().has(w) and not w.has_job())
	var g: Worker = ws[0]
	verdict("C3 рабочий на жиле (из блока B) — не бездельник", g.has_job() and not hud._idle_workers().has(g),
		"состояние %d" % g.state)
	w.carrying_amount = 0.0

# ── D. КНОПКИ СТРОЯ ПЕРЕСТРАИВАЮТ СРАЗУ ──────────────────────────────────────
func _posts(men: Array) -> Array:
	var out: Array = []
	for u in men:
		out.append((u as Unit).post_pos)
	return out

func _moved_share(men: Array, before: Array) -> float:
	var n := 0
	for i in range(men.size()):
		if ((men[i] as Unit).post_pos - (before[i] as Vector3)).length() > 0.3:
			n += 1
	return float(n) / float(maxi(men.size(), 1))

## Доля бойцов, чей пост — место из разметки отряда (squads[sid]["slots"])
func _on_new_slots(squads: Array) -> float:
	var n := 0
	var tot := 0
	for s in squads:
		var men: Array = s
		var sid: int = (men[0] as Unit).squad_id
		var sl: Array = (GameManager.squads[sid] as Dictionary).get("slots", [])
		for u in men:
			tot += 1
			var pp: Vector3 = (u as Unit).post_pos
			for q in sl:
				if Vector2((q as Vector3).x - pp.x, (q as Vector3).z - pp.z).length() < 0.15:
					n += 1
					break
	return float(n) / float(maxi(tot, 1))

## Глубина центра постов отряда вдоль курса
func _sq_depth(men: Array, course: Vector3) -> float:
	var acc := 0.0
	for u in men:
		acc += (u as Unit).post_pos.dot(course)
	return acc / float(maxi(men.size(), 1))

## Число эшелонов: кластеры глубин отрядов с разрывом > 2 м
func _echelons(squads: Array, course: Vector3) -> int:
	var ds: Array = []
	for s in squads:
		ds.append(_sq_depth(s as Array, course))
	ds.sort()
	var n := 1
	for i in range(1, ds.size()):
		if float(ds[i]) - float(ds[i - 1]) > 2.0:
			n += 1
	return n

func _block_d() -> void:
	print("\n═════ D. КНОПКИ СТРОЯ [1]/[2]/[3] — СРАЗУ, БЕЗ ПКМ ═════")
	verdict("D0 ручка form_button_apply_now включена", _Opt.form_button_apply_now)
	var all: Array = []
	for s in _sp:
		all.append_array(s as Array)
	sm.formation_mode = sm.FORM_WIDE
	sm.formation_front = 0
	# ТЗ 24.11.2026: кнопки — только при 2+ боевых отрядах. Без выделения и при
	# одном отряде клик не делает ничего (ни режима, ни перестройки)
	sm.select_units([])
	await frames(2)
	var o0: int = sm.form_inplace_orders
	_panel_click(1)
	verdict("D1 без выделения кнопка [2] ничего не делает", sm.form_inplace_orders == o0
		and int(sm.formation_mode) == int(sm.FORM_WIDE))
	var one: Array = _sp[0]
	await _select(one)
	var before_one: Array = _posts(one)
	_panel_click(1)
	_panel_click(2)
	await frames(12)
	verdict("D1б один отряд: кнопки [2] и [3] — 0 перестроек, режим и расстановка не сменились",
		sm.form_inplace_orders == o0 and int(sm.formation_mode) == int(sm.FORM_WIDE)
		and int(sm.formation_front) == 0 and _moved_share(one, before_one) < 0.05,
		"приказов %d, режим %d, расстановка %d" % [sm.form_inplace_orders - o0, int(sm.formation_mode), int(sm.formation_front)])
	var fp = main.minimap.formation_panel
	fp._en_t = 0.0
	await frames(3)
	verdict("D1в один отряд: плитки неактивны (тусклые)", not bool(fp._enabled))
	# A/B: ручка выключена — кнопка при одном отряде ставит режим (прежнее), без перестройки
	_Opt.form_button_apply_now = false
	_panel_click(1)
	await frames(4)
	verdict("D1г A/B: ручка выключена — кнопка при одном отряде ставит режим, перестроек 0",
		int(sm.formation_mode) == int(sm.FORM_DEEP) and sm.form_inplace_orders == o0)
	_Opt.form_button_apply_now = true
	sm.formation_mode = sm.FORM_WIDE
	await _select(all)
	var before: Array = _posts(all)
	_panel_click(1)
	await frames(12)
	var sid0: int = (all[0] as Unit).squad_id
	var course: Vector3 = GameManager.squad_course(sid0)
	var moved: float = _moved_share(all, before)
	var ech2: int = _echelons(_sp, course)
	var on_slots: float = _on_new_slots(_sp)
	verdict("D2 6 отрядов + кнопка [2]: новые посты без ПКМ (пост каждого — место новой разметки отряда)",
		sm.form_inplace_orders == o0 + 1 and on_slots >= 0.999 and moved >= 0.5,
		"приказов %d, на местах разметки %.0f %%, сдвинуто %.0f %%" % [sm.form_inplace_orders - o0, on_slots * 100.0, moved * 100.0])
	verdict("D3 [2] — глубокий фронт: %d эшелона (deep_row_counts(6) = %s)" % [ech2, str(sm.deep_row_counts(6))],
		ech2 == (sm.deep_row_counts(6) as Array).size())
	# Перестроение на месте: центр постов недалеко от прежнего центра группы
	var c_before := Vector3.ZERO
	for p in before:
		c_before += p
	c_before /= float(before.size())
	var c_after := Vector3.ZERO
	for u in all:
		c_after += (u as Unit).post_pos
	c_after /= float(all.size())
	var shift: float = Vector2(c_after.x - c_before.x, c_after.z - c_before.z).length()
	var frb := -INF
	for p in before:
		frb = maxf(frb, (p as Vector3).dot(course))
	var fra := -INF
	for u in all:
		fra = maxf(fra, (u as Unit).post_pos.dot(course))
	verdict("D4а [1]→[2] на месте: передняя кромка не ушла вперёд (≤ 1 м)", fra - frb <= 1.0, "%+.2f м" % (fra - frb))
	verdict("D4 на месте: центр постов сдвинулся < 12 м", shift < 12.0, "%.1f м" % shift)
	var before1: Array = _posts(all)
	_panel_click(0)
	await frames(12)
	course = GameManager.squad_course(sid0)
	# ТЗ 24.11.2026, п. 4: перестроение НА МЕСТЕ — передняя кромка не уходит вперёд
	# (к реке/броду): ни [2]→[1], ни [1]→[2]
	var fr0 := -INF
	for p in before1:
		fr0 = maxf(fr0, (p as Vector3).dot(course))
	var fr1 := -INF
	for u in all:
		fr1 = maxf(fr1, (u as Unit).post_pos.dot(course))
	verdict("D4б [2]→[1] на месте: передняя кромка не ушла вперёд (≤ 1 м)", fr1 - fr0 <= 1.0, "%+.2f м" % (fr1 - fr0))
	var ech1: int = _echelons(_sp, course)
	verdict("D5 кнопка [1]: перестроились сразу в одну линию блоков", _moved_share(all, before1) >= 0.5 and ech1 == 1
		and int(sm.formation_mode) == int(sm.FORM_WIDE),
		"эшелонов %d, сдвинуто %.0f %%" % [ech1, _moved_share(all, before1) * 100.0])
	# D5б: отставший в 15 м позади строя не тянет перестроение вперёд
	var lag := all[all.size() - 1] as Unit
	lag.global_position = lag.global_position - course * 15.0
	lag.post_pos = Vector3.ZERO
	var before5: Array = _posts(all)
	var frl := -INF
	for p in before5:
		frl = maxf(frl, (p as Vector3).dot(course))
	_panel_click(1)
	await frames(12)
	var frl2 := -INF
	for u in all:
		frl2 = maxf(frl2, (u as Unit).post_pos.dot(course))
	verdict("D5б отставший в 15 м позади: передняя кромка не ушла вперёд (≤ 1 м)", frl2 - frl <= 1.0, "%+.2f м" % (frl2 - frl))
	# [3]: смешанное выделение — вперёд встаёт род, первый в расстановке
	var ar: Array = []
	for i in range(2):
		ar.append(_squad("archer", _base + Vector3(-6.0 + float(i) * 8.0, 0, 14.0), 10))
	await pframes(3)
	for s in ar:
		for u in s:
			(u as Unit).set_tick(false)
	var mix: Array = (_sp[0] as Array) + (_sp[1] as Array) + (_sp[2] as Array) + (ar[0] as Array) + (ar[1] as Array)
	await _select(mix)
	var ok3 := true
	var seen: Array = []
	for k in range(4):
		var o1: int = sm.form_inplace_orders
		_panel_click(2)
		await frames(12)
		var crs: Vector3 = GameManager.squad_course(sid0)
		var dsp: float = (_sq_depth(_sp[0], crs) + _sq_depth(_sp[1], crs) + _sq_depth(_sp[2], crs)) / 3.0
		var dar: float = (_sq_depth(ar[0], crs) + _sq_depth(ar[1], crs)) / 2.0
		var order: Array = _Forms.rank_order(int(sm.formation_front))
		var want_sp_front: bool = order.find("spearman") < order.find("archer")
		var sp_front: bool = dsp > dar
		seen.append("%d:%s" % [sm.formation_front, "копья" if sp_front else "луки"])
		if sm.form_inplace_orders != o1 + 1 or sp_front != want_sp_front:
			ok3 = false
	verdict("D6 кнопка [3] ×4: каждый клик перестраивает сразу, впереди — род, первый в расстановке",
		ok3, str(seen))
	sm.formation_front = 0

## Настоящее нажатие клавиши через вьюпорт (push_input, in_local_coords = true):
## доходит до SelectionManager._unhandled_input тем же путём, что ввод игрока
func _key(k: Key, ctrl: bool = false) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = down
		ev.ctrl_pressed = ctrl
		get_viewport().push_input(ev, true)

# ── E. КЛАВИШИ 1/2/3 — КОНТРОЛЬНЫЕ ГРУППЫ (ТЗ 24.11.2026, разворот) ────────
## Вне растяга ПКМ голые 1/2/3 при выделенных отрядах вызывают группу и НЕ
## перестраивают; Ctrl+2 сохраняет группу; строй с клавиш — только в растяге
func _block_e() -> void:
	print("\n═════ E. КЛАВИШИ 1/2/3 ВНЕ РАСТЯГА — ГРУППЫ, БЕЗ ПЕРЕСТРОЙКИ ═════")
	var all: Array = []
	for s in _sp:
		all.append_array(s as Array)
	for i in range(9):
		sm._groups[i] = []
	sm.formation_mode = sm.FORM_WIDE
	sm.formation_front = 0
	await _select(all)
	var o0: int = sm.form_inplace_orders
	_key(KEY_2, true)
	await frames(4)
	verdict("E1 Ctrl+2 сохраняет группу 2, перестройки нет",
		(sm._groups[1] as Array).size() == all.size() and sm.form_inplace_orders == o0,
		"в группе %d из %d" % [(sm._groups[1] as Array).size(), all.size()])
	var two: Array = (_sp[0] as Array) + (_sp[1] as Array)
	await _select(two)
	var before: Array = _posts(all)
	var pr0: int = sm.formation_key_presses
	_key(KEY_2)
	await frames(12)
	verdict("E2 клавиша 2 (настоящий ввод) при 2 выделенных отрядах вызывает группу 2",
		sm.selected_units.size() == all.size(), "выделено %d из %d" % [sm.selected_units.size(), all.size()])
	verdict("E3 клавиша 2 вне растяга не перестраивает и режим не трогает",
		sm.form_inplace_orders == o0 and _moved_share(all, before) < 0.05
		and int(sm.formation_mode) == int(sm.FORM_WIDE) and sm.formation_key_presses == pr0,
		"приказов %d, сдвинуто %.0f %%, режим %d" % [sm.form_inplace_orders - o0,
			_moved_share(all, before) * 100.0, int(sm.formation_mode)])
	# Пустые группы 1 и 3: выделение остаётся, строй и расстановка стоят
	_key(KEY_1)
	_key(KEY_3)
	await frames(12)
	verdict("E4 клавиши 1 и 3 (пустые группы): ни перестройки, ни смены режима/расстановки",
		sm.form_inplace_orders == o0 and _moved_share(all, before) < 0.05
		and int(sm.formation_mode) == int(sm.FORM_WIDE) and int(sm.formation_front) == 0
		and sm.selected_units.size() == all.size())
	sm.formation_front = 0
	sm.formation_mode = sm.FORM_WIDE
