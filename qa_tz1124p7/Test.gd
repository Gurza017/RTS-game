extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД ТЗ 24.11.2026, п. 7: карточка разведки, ауры в итоге статов, единый
## такт белого мигания
## ═══════════════════════════════════════════════════════════════════════════
##   A  ауры в таблице своего отряда (stat_aura_seg): аура монаха — бирюзовый
##      отрезок и итог; подавление боссом — не в итоге, красная рамка, подсказка;
##      штандарт (RelicManager._buff) — вынут из «опыта» в ауру, итог тот же;
##   R  карточка разведки (recon_card_full): флажок ранга со шкалой опыта, значки
##      статов, кнопок приказов нет;
##   S  единый такт (blink_sync): яркость «!», доля белого у флага и вспышка
##      бойцов паникующего отряда — одна фаза StateMarkers.blink_level().
## Запуск: godot --headless --path . res://qa_tz1124p7/Test.tscn

const _GS := preload("res://scripts/game_settings.gd")
const _SM := preload("res://scripts/fx/StateMarkers.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const F := Constants.FACTION_PLAYER
const E := Constants.FACTION_ENEMY

var main = null
var hud = null
var sm = null
var mk = null
var _pass := 0
var _fail := 0
var _done := false
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 240 с")
			_finish())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func wait_sec(s: float) -> void:
	await get_tree().create_timer(s).timeout

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_tz1124p7: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit(1 if _fail > 0 else 0)

func _squad(kind: String, at: Vector3, n: int, fac: int, level: int = 0) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i % 5) * 0.8, 0.0, float(i / 5) * 0.8)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	(GameManager.squads[sid] as Dictionary)["level"] = level
	return [sid, men]

func _find_deep(root: Node, nm: String) -> Node:
	if root == null:
		return null
	if root.name == nm:
		return root
	for c in root.get_children():
		var r := _find_deep(c, nm)
		if r != null:
			return r
	return null

func _free(men: Array) -> void:
	for m in men:
		if m != null and is_instance_valid(m):
			m.queue_free()

func _select(men: Array) -> void:
	sm._clear_selection()
	for m in men:
		sm._select(m)
	GameManager.on_selection_changed(sm.selected_units, true)

func _total(key: String) -> String:
	var rt = hud._stat_rows.get(key)
	if rt == null or not is_instance_valid(rt):
		return ""
	return hud._strip_bbcode(String(rt.text)).strip_edges()

func _run() -> void:
	_GS.load_view_settings()
	_GS._state_markers = true
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	await pframes(20)
	hud = main.hud
	sm = main.selection_manager
	for k in ["enemy_ai", "goblin_ai", "gnoll_ai", "goblin_reserve", "enemy_guard", "assault_event", "cav_commander", "raid_manager", "boss_commander"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n) and n is Node:
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)
	GameManager.pop_limit_enabled = false
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	print("ручки: stat_aura_seg=%s recon_card_full=%s blink_sync=%s" % [_Opt.stat_aura_seg, _Opt.recon_card_full, _Opt.blink_sync])
	await _a_auras()
	await _r_recon()
	await _s_blink()
	_finish()

# ═════════════════════════════════════════════════════════════════════════════
# A. АУРЫ В ИТОГЕ СТАТОВ
# ═════════════════════════════════════════════════════════════════════════════
func _a_auras() -> void:
	print("\n═════ A. АУРЫ В ИТОГЕ ═════")
	var at := Vector3(10.0, 0.0, 10.0)
	main._clear_trees(at, 15.0)
	var sq: Array = _squad("spearman", at, 10, F)
	var men: Array = sq[1]
	await pframes(3)
	_select(men)
	await frames(4)
	var bar = hud._stat_bars.get("attack")
	var t0: String = _total("attack")
	verdict("A0 без аур бирюзового отрезка нет", bar != null and is_zero_approx(float(bar.aura)) and is_zero_approx(float(bar.aura_off)),
		"итог %s" % t0)
	# Аура монаха: +3 к удару рукопашным, +2 к броне
	var until: int = Unit.now_ms + 60000
	for m in men:
		(m as Unit).aura_apply(2.0, 3.0, 0.0, until)
	_select(men)
	await frames(4)
	bar = hud._stat_bars.get("attack")
	var t1: String = _total("attack")
	var bar_ar = hud._stat_bars.get("armor")
	verdict("A1 аура монаха: бирюзовый отрезок +3 у атаки, +2 у брони",
		bar != null and absf(float(bar.aura) - 3.0) < 0.01 and bar_ar != null and absf(float(bar_ar.aura) - 2.0) < 0.01,
		"атака %.2f, броня %.2f" % [float(bar.aura) if bar != null else -1.0, float(bar_ar.aura) if bar_ar != null else -1.0])
	verdict("A2 итог атаки вырос на 3", t0.is_valid_float() and t1.is_valid_float() and absf(float(t1) - float(t0) - 3.0) < 0.6,
		"%s → %s" % [t0, t1])
	verdict("A3 подсказка строки расписывает ауру", bar != null and String(bar.tooltip_text).contains("Аура монаха"),
		String(bar.tooltip_text).replace("\n", " | ") if bar != null else "")
	# Подавление боссом: бонус не действует — не в итоге, красная рамка
	for m in men:
		(m as Unit)._suppressed_until_ms = Unit.now_ms + 60000
	var r0: int = hud.stat_aura_refreshes
	await wait_sec(0.8)
	bar = hud._stat_bars.get("attack")
	var t2: String = _total("attack")
	verdict("A4 открытая таблица освежилась сама (такт аур)", hud.stat_aura_refreshes > r0, "переписей %d → %d" % [r0, hud.stat_aura_refreshes])
	verdict("A5 подавлено: в итоге нет, отмечено красным (aura_off 3)",
		bar != null and is_zero_approx(float(bar.aura)) and absf(float(bar.aura_off) - 3.0) < 0.01 and t2 == t0,
		"aura %.2f off %.2f, итог %s (без аур %s)" % [float(bar.aura) if bar != null else -1.0, float(bar.aura_off) if bar != null else -1.0, t2, t0])
	verdict("A6 подсказка: «ПОДАВЛЕНА Свинобоссом»", bar != null and String(bar.tooltip_text).contains("ПОДАВЛЕНА"),
		String(bar.tooltip_text).replace("\n", " | ") if bar != null else "")
	for m in men:
		(m as Unit)._suppressed_until_ms = 0
		(m as Unit)._aura_until_ms = 0
	# Штандарт: RelicManager вписывает прибавку в vet_attack — она обязана уйти из
	# «опыта» в ауру, итог тот же, что и у боя
	var rm: Node = GameManager.relic_mgr()
	rm.set_process(false)
	rm.set_physics_process(false)
	for m in men:
		rm._applied[(m as Unit).get_instance_id()] = rm._buff(m, 2)
	_select(men)
	await frames(4)
	bar = hud._stat_bars.get("attack")
	var ra: Array = rm.aura_parts_on(men[0])
	var t3: String = _total("attack")
	var u0: Unit = men[0]
	var real: float = u0.attack_damage + u0._upgrade_damage_bonus()
	verdict("A7 штандарт ур.2: отрезок ауры = его атаке, «опыт» без него",
		bar != null and not ra.is_empty() and absf(float(bar.aura) - float(ra[0])) < 0.01 and absf(float(bar.vet) - (u0.vet_attack - float(ra[0]))) < 0.01,
		"аура %.2f (штандарт %.2f), вет %.2f" % [float(bar.aura) if bar != null else -1.0, float(ra[0]) if not ra.is_empty() else -1.0, float(bar.vet) if bar != null else -1.0])
	verdict("A8 итог атаки = урон в бою (attack_damage + _upgrade_damage_bonus)", t3.is_valid_float() and absf(float(t3) - real) < 0.6,
		"итог %s, бой %.1f" % [t3, real])
	var cdb = hud._stat_bars.get("cooldown")
	verdict("A9 кулдаун: срез штандарта — отрезком ауры", cdb != null and absf(float(cdb.aura) - float(ra[1])) < 0.01,
		"%.3f / %.3f" % [float(cdb.aura) if cdb != null else -1.0, float(ra[1]) if not ra.is_empty() else -1.0])
	for iid in rm._applied.keys():
		rm._unbuff(rm._applied[iid])
	rm._applied.clear()
	sm._clear_selection()
	GameManager.on_selection_changed(sm.selected_units, true)
	_free(men)
	await pframes(3)

# ═════════════════════════════════════════════════════════════════════════════
# R. КАРТОЧКА РАЗВЕДКИ
# ═════════════════════════════════════════════════════════════════════════════
func _r_recon() -> void:
	print("\n═════ R. КАРТОЧКА РАЗВЕДКИ ═════")
	var at := Vector3(-20.0, 0.0, 10.0)
	main._clear_trees(at, 15.0)
	var sq: Array = _squad("spearman", at, 8, E, 2)
	var men: Array = sq[1]
	var sid: int = sq[0]
	GameManager.squads[sid]["kills"] = _UCfgL.veteran_threshold("spearman", 2)
	await pframes(3)
	sm._clear_selection()
	GameManager.on_selection_changed(sm.selected_units, true)
	hud.show_recon(men)
	await frames(4)
	verdict("R1 карточка разведки открыта, кнопок нет", hud.recon_visible() and hud.button_container.get_child_count() == 0,
		"кнопок %d" % hud.button_container.get_child_count())
	var flag: Node = hud._xp_row.get_node_or_null("XpFlag") if hud._xp_row != null else null
	verdict("R2 флажок ранга и шкала опыта в карточке", hud._xp_row != null and hud._xp_row.visible and flag != null,
		"строка %s, флажок %s" % [str(hud._xp_row.visible) if hud._xp_row != null else "нет", str(flag != null)])
	var ic: Node = _find_deep(hud._stat_panel, "StatIcon_attack")
	var ic2: Node = _find_deep(hud._stat_panel, "StatIcon_health")
	verdict("R3 значки статов в таблице разведки", ic is TextureRect and (ic as TextureRect).texture != null
		and ic2 is TextureRect and (ic2 as TextureRect).texture != null)
	var bonus: Node = _find_deep(hud._stat_panel, "BonusColumn")
	verdict("R4 колонка наград на месте", bonus != null)
	sm.clear_recon()
	_free(men)
	await pframes(3)

const _UCfgL := preload("res://scripts/unit_stats_config.gd")

# ═════════════════════════════════════════════════════════════════════════════
# S. ЕДИНЫЙ ТАКТ МИГАНИЯ
# ═════════════════════════════════════════════════════════════════════════════
func _s_blink() -> void:
	print("\n═════ S. ЕДИНЫЙ ТАКТ ═════")
	mk = GameManager.state_markers()
	if mk == null:
		verdict("S0 модуль значков есть", false)
		return
	mk.view_cull = false
	var at := Vector3(30.0, 0.0, -20.0)
	main._clear_trees(at, 15.0)
	var sq: Array = _squad("spearman", at, 12, F, 1)
	var men: Array = sq[1]
	var sid: int = sq[0]
	await pframes(5)
	GameManager._start_panic(sid)
	GameManager._drain_panic_queue(true)
	await pframes(5)
	mk.refresh_now()
	await wait_sec(0.5)
	verdict("S1 отряд в панике, значок мигает", GameManager.squad_panicked(sid) and mk.pulsing(sid))
	var max_flag := 0.0
	var max_icon := 0.0
	var max_unit := 0.0
	var lo := 1.0
	var hi := 0.0
	var n := 0
	var units_seen := 0
	var t_end: int = Time.get_ticks_msec() + 2200
	while Time.get_ticks_msec() < t_end:
		await get_tree().process_frame
		if not GameManager.squads.has(sid):
			break
		var sl: Variant = mk._by_key.get(sid)
		if sl == null or float(sl.fade) < 0.999:
			continue
		var bl: float = _SM.blink_level()
		var a: float = float(sl.spr.modulate.a)
		var ia: float = (a - _SM.GARLAND_SMOOTH_DIM) / (1.0 - _SM.GARLAND_SMOOTH_DIM) if _Opt.panic_garland else \
			(a - _SM.PANIC_SOFT_MIN) / (1.0 - _SM.PANIC_SOFT_MIN)
		max_icon = maxf(max_icon, absf(ia - bl))
		var bn: Variant = GameManager.squads[sid].get("banner")
		if bn != null and is_instance_valid(bn) and (bn as MeshInstance3D).mesh != null:
			var mat: Material = ((bn as MeshInstance3D).mesh as QuadMesh).material
			var w: Variant = (mat as ShaderMaterial).get_shader_parameter("mix_amt") if mat is ShaderMaterial else null
			if w != null:
				max_flag = maxf(max_flag, absf(float(w) - bl))
		var ul: float = float(mk.blink_unit_level) / _SM.BLINK_UNIT_PEAK
		max_unit = maxf(max_unit, absf(ul - bl))
		lo = minf(lo, bl)
		hi = maxf(hi, bl)
		units_seen = maxi(units_seen, int(mk.blink_units))
		n += 1
	verdict("S2 такт прошёл целиком (0 → 1)", lo < 0.05 and hi > 0.95 and n > 20, "мин %.2f макс %.2f замеров %d" % [lo, hi, n])
	verdict("S3 «!» в фазе такта (≤ физкадра часов, 0.1)", max_icon <= 0.1, "%.3f" % max_icon)
	verdict("S4 флаг в фазе такта (≤ шага записи 0.03 + кадр)", max_flag <= 0.12, "%.3f" % max_flag)
	verdict("S5 бойцы в фазе такта (запись 30 Гц, ≤ 0.2)", max_unit <= 0.2 and units_seen > 0,
		"%.3f, бойцов в такте %d" % [max_unit, units_seen])
	GameManager.squads[sid]["panic_until"] = Unit.game_ms() + 100
	var t := 0
	while t < 300 and int(GameManager.squads[sid].get("panic_until", 0)) != 0:
		await pframes(5)
		t += 5
	mk.refresh_now()
	await wait_sec(0.3)
	verdict("S6 паника кончилась — бойцы выпали из такта", int(mk.blink_units) == 0, "в такте %d" % int(mk.blink_units))
	_free(men)
	await pframes(3)
