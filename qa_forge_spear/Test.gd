extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_forge_spear — КУЗНИЦА КОПЕЙЩИКА, РЯДЫ 1-2 (ТЗ 02.11.2026, письмо 9)
## ═══════════════════════════════════════════════════════════════════════════
##   A КОНФИГ = ЭСКИЗ — имена, иконки (файлы есть), описание, ИТОГОВЫЕ цены.
##   B ТЕКСТ = МЕХАНИКА — изученный узел даёт ровно то, что написано: урон,
##     броня, запас HP (и стоящим), напор, мораль.
##   C ФАЛАНГА / ПРИЁМ КОПЬЯ — стена копий бьёт 100 % без «Приёма», 300 %
##     с ним, без двойного умножения; рукопашный по всаднику ×3 с «Приёмом».
##   D СКОРОСТЬ ПОСТРОЕНИЯ — «Награды за заслуги»: ход на место в строю ×1.3.
##   E КАРТОЧКА — эталон: название+иконка, цена, черта, эффект, статус;
##     строк «Тип:» и «Нужно …» нет.
## Запуск: godot --headless --path . res://qa_forge_spear/Test.tscn

const F := Constants.FACTION_PLAYER
const _Forge := preload("res://scripts/forge_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(300.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, info: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  (" + info + ")") if info != "" else ""])

func _finish() -> void:
	print("\n═════ ИТОГ qa_forge_spear: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(uid: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _labels(n: Node, out: Array) -> void:
	if n is Label:
		out.append((n as Label).text)
	elif n is RichTextLabel:
		out.append((n as RichTextLabel).get_parsed_text())
	for c in n.get_children():
		_labels(c, out)

## Эскиз владельца: ячейка → [имя, иконка, {ресурс: итог}]
const SKETCH := {
	"1a": ["Сержант", "icon_sword.png", {"wood": 300, "gold": 200, "food": 300}],
	"1b": ["Стёганка", "icon_shield.png", {"wood": 200, "gold": 300, "food": 500}],
	"1c": ["Закалка", "icon_heart.png", {"wood": 300, "gold": 300, "food": 600}],
	"1d": ["Фаланга", "icon_tripple_arrows_2.png", {"wood": 1000, "gold": 1000, "food": 1000}],
	"2a": ["Длинное древко", "icon_trap_spears.png", {"wood": 700, "stone": 300, "gold": 500, "food": 700}],
	"2b": ["Кольчуги", "icon_broken_sword.png", {"wood": 1500, "stone": 300, "gold": 700, "food": 800}],
	"2c": ["Награды за заслуги", "icon_gold.png", {"wood": 800, "stone": 300, "gold": 650, "food": 900}],
	"2d": ["Приём копья", "icon_spear_receive.png", {"wood": 1200, "stone": 1400, "gold": 1200, "food": 2200}],
}
const RES := {"wood": Constants.RESOURCE_WOOD, "stone": Constants.RESOURCE_STONE,
	"gold": Constants.RESOURCE_GOLD, "food": Constants.RESOURCE_FOOD}

func _run() -> void:
	Engine.max_fps = 0
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(12)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	GameManager.reset_research()

	print("═════ A. КОНФИГ = ЭСКИЗ ═════")
	var bad_name: Array = []
	var bad_icon: Array = []
	var bad_cost: Array = []
	for cell in SKETCH:
		var sk: Array = SKETCH[cell]
		var n: Dictionary = _Forge.get_node("spearman_" + String(cell))
		if String(n.get("name", "")) != String(sk[0]):
			bad_name.append("%s=%s" % [cell, n.get("name", "")])
		if String(n.get("icon", "")) != String(sk[1]) \
				or not ResourceLoader.exists(_UCfg.smith_icon_path(String(sk[1]))):
			bad_icon.append(cell)
		var cost: Dictionary = _UCfg.upgrade_cost(n)
		var want: Dictionary = sk[2]
		var ok := cost.size() == want.size()
		for r in want:
			if absf(float(cost.get(RES[r], -1.0)) - float(want[r])) > 0.5:
				ok = false
		if not ok:
			bad_cost.append("%s %s" % [cell, str(cost)])
	verdict("A1 имена рядов 1-2 по эскизу", bad_name.is_empty(), str(bad_name))
	verdict("A2 иконки по эскизу и файлы на месте", bad_icon.is_empty(), str(bad_icon))
	verdict("A3 цены — итоговые числа эскиза (без множителей ряда)", bad_cost.is_empty(), str(bad_cost))
	var d1: String = String(_Forge.get_node("spearman_1d").get("desc", ""))
	var d2: String = String(_Forge.get_node("spearman_2d").get("desc", ""))
	verdict("A4 описания: фаланга 100 %, приём копья 300 %", ("100 %" in d1 or "100%" in d1) and "300 %" in d2, d1 + " | " + d2)

	print("═════ B. ТЕКСТ = МЕХАНИКА ═════")
	var p0 := Vector3(40.0, 0.0, 40.0)
	var sp: Unit = _spawn("spearman", F, p0)
	await pframes(3)
	var atk0: float = sp._upgrade_damage_bonus()
	var hp0: float = sp.max_health
	var mor0: float = sp._effective_morale()
	var push0: float = GameManager.unit_bonus(F, "spearman", "bonus_push")
	var arm0: float = GameManager.unit_bonus(F, "spearman", "bonus_armor")
	GameManager.finish_research(F, "spearman_1a")
	verdict("B1 «Сержант»: +2 к урону удара", absf(sp._upgrade_damage_bonus() - atk0 - 2.0) < 0.01,
		"%.2f → %.2f" % [atk0, sp._upgrade_damage_bonus()])
	GameManager.finish_research(F, "spearman_1b")
	verdict("B2 «Стёганка»: +2 к броне", absf(GameManager.unit_bonus(F, "spearman", "bonus_armor") - arm0 - 2.0) < 0.01)
	GameManager.finish_research(F, "spearman_1c")
	await pframes(2)
	verdict("B3 «Закалка»: +12 к запасу HP стоящему", absf(sp.max_health - hp0 - 12.0) < 0.01,
		"%.0f → %.0f" % [hp0, sp.max_health])
	var atk1: float = sp._upgrade_damage_bonus()
	GameManager.finish_research(F, "spearman_2a")
	verdict("B4 «Длинное древко»: +2 к урону и +2 к напору",
		absf(sp._upgrade_damage_bonus() - atk1 - 2.0) < 0.01
		and absf(GameManager.unit_bonus(F, "spearman", "bonus_push") - push0 - 2.0) < 0.01)
	var arm1: float = GameManager.unit_bonus(F, "spearman", "bonus_armor")
	GameManager.finish_research(F, "spearman_2b")
	verdict("B5 «Кольчуги»: +2 к броне и +10 к морали",
		absf(GameManager.unit_bonus(F, "spearman", "bonus_armor") - arm1 - 2.0) < 0.01
		and absf(sp._effective_morale() - mor0 - 10.0 * _UCfg.stance_stat(sp.stance, "morale_mult", 1.0)) < 0.01,
		"мораль %.1f → %.1f" % [mor0, sp._effective_morale()])
	var hp1: float = sp.max_health
	GameManager.finish_research(F, "spearman_2c")
	await pframes(2)
	verdict("B6 «Награды за заслуги»: +20 к запасу HP и +30 % построения",
		absf(sp.max_health - hp1 - 20.0) < 0.01
		and absf(GameManager.unit_bonus(F, "spearman", "bonus_reform_speed") - 0.3) < 0.001,
		"HP %.0f → %.0f" % [hp1, sp.max_health])

	# ── Узлы 3A / 4D / 5D (ТЗ 17.11.2026): эффекты переделаны ──────────────
	print("═════ B2. «ЛЁГКИЙ ШАГ», «НАТИСК ФАЛАНГИ», «МУШТРА» ═════")
	var spd0: float = GameManager.unit_bonus(F, "spearman", "bonus_speed")
	var cd0: float = sp._effective_cooldown()
	var push1: float = GameManager.unit_bonus(F, "spearman", "bonus_push")
	GameManager.finish_research(F, "spearman_3a")
	verdict("G1 «Лёгкий шаг»: удар чаще на 0.2 с, скорость хода не растёт, напор вырос",
		absf(cd0 - sp._effective_cooldown() - 0.2) < 0.01
		and absf(GameManager.unit_bonus(F, "spearman", "bonus_speed") - spd0) < 0.001
		and GameManager.unit_bonus(F, "spearman", "bonus_push") > push1 + 0.01,
		"перезарядка %.2f → %.2f, напор %.1f → %.1f" % [cd0, sp._effective_cooldown(), push1,
			GameManager.unit_bonus(F, "spearman", "bonus_push")])
	var hp2: float = sp.max_health
	var tr0: float = GameManager.unit_bonus(F, "spearman", "bonus_train")
	GameManager.finish_research(F, "spearman_5d")
	await pframes(2)
	verdict("G2 «Муштра копейщиков»: +20 к запасу HP, найм не ускоряется",
		absf(sp.max_health - hp2 - 20.0) < 0.01
		and absf(GameManager.unit_bonus(F, "spearman", "bonus_train") - tr0) < 0.001,
		"HP %.0f → %.0f" % [hp2, sp.max_health])
	var ssp := sp as Spearman
	var cd1: float = ssp._effective_cooldown()
	var run0: float = ssp._effective_speed()
	var dmg0: float = ssp._strike_damage()
	ssp.start_phalanx_push()
	verdict("G3 «Натиск Фаланги»: серия взведена, перезарядка −30 %, ход не замедлен",
		ssp.phalanx_push_hits_left() == Spearman.PHALANX_PUSH_HITS
		and absf(ssp._effective_cooldown() - maxf(cd1 * Spearman.PHALANX_SERIES_CD, _UCfg.MIN_COOLDOWN)) < 0.01
		and absf(ssp._effective_speed() - run0) < 0.001,
		"перезарядка %.2f → %.2f, ход %.2f → %.2f" % [cd1, ssp._effective_cooldown(), run0, ssp._effective_speed()])
	var heavy := 0
	for _i in range(Spearman.PHALANX_PUSH_HITS):
		if ssp._strike_damage() > dmg0 * 1.01:
			heavy += 1
	verdict("G4 десять тяжёлых ударов, затем обычный темп без оттеснения",
		heavy == Spearman.PHALANX_PUSH_HITS and not ssp.phalanx_push_active() and not ssp.phalanx_wall_active()
		and absf(ssp._strike_damage() - dmg0) < 0.01 and absf(ssp._effective_cooldown() - cd1) < 0.01,
		"тяжёлых %d, серия идёт=%s, удар %.1f (обычный %.1f)" % [heavy, str(ssp.phalanx_push_active()), ssp._strike_damage(), dmg0])

	print("═════ C. ФАЛАНГА / ПРИЁМ КОПЬЯ ═════")
	var rider: Unit = _spawn("goblin_rider", Constants.FACTION_GOBLIN, p0 + Vector3(0.0, 0.0, -1.2))
	rider.set_tick(false)
	rider.current_health = rider.max_health * 100.0
	await pframes(2)
	GameManager.finish_research(F, "spearman_1d")
	verdict("C1 «Фаланга» без «Приёма копья» — стена 100 %", absf(sp.spear_wall_mult() - 1.0) < 0.001,
		"×%.2f" % sp.spear_wall_mult())
	sp.attack_target = rider
	var plain: float = sp._strike_damage()
	var h0: float = rider.current_health
	sp.spear_wall_strike(rider)
	var got1: float = h0 - rider.current_health
	GameManager.finish_research(F, "spearman_2d")
	verdict("C2 «Приём копья» — стена 300 %", absf(sp.spear_wall_mult() - 3.0) < 0.001)
	var giant: float = sp._strike_damage()
	# Разворот 16.11.2026, письмо 11 (spear_cav_counter_only): ×3 по КОННИЦЕ —
	# только контрударом при встрече натиска; в рубке — обычный удар
	if load("res://scripts/perf_config.gd").spear_cav_counter_only:
		verdict("C3 рукопашный по всаднику с «Приёмом копья» — обычный удар (×3 только контрударом)",
			absf(giant - plain) < 0.05 and rider.is_cavalry(), "%.2f → %.2f" % [plain, giant])
	else:
		verdict("C3 рукопашный по всаднику ×3 с «Приёмом копья»", absf(giant - plain * 3.0) < 0.05,
			"%.2f → %.2f" % [plain, giant])
	rider._counter_hit_until_ms = 0
	var h1: float = rider.current_health
	sp.spear_wall_strike(rider)
	var got3: float = h1 - rider.current_health
	verdict("C4 удар стены ×3 к удару фаланги, без двойного ×3 приёма", got1 > 0.0 and absf(got3 / got1 - 3.0) < 0.15,
		"100 %%: %.1f, 300 %%: %.1f" % [got1, got3])
	verdict("C5 стена останавливает всадника (разгон и напор сняты)", not rider.is_charging
		and rider._counter_hit_until_ms > Unit.now_ms)
	sp.attack_target = null

	print("═════ D. СКОРОСТЬ ПОСТРОЕНИЯ ═════")
	sp.command_move(p0 + Vector3(12.0, 0.0, 0.0))
	await pframes(2)
	sp._reform_permit = 0.0
	var v0: float = sp._effective_speed()
	sp._reform_permit = 3.0
	var v1: float = sp._effective_speed()
	verdict("D1 ход на место в строю ×1.3 под окном смыкания", sp.state == Unit.State.MOVING
		and absf(v1 / maxf(v0, 0.001) - 1.3) < 0.01, "%.2f → %.2f" % [v0, v1])

	print("═════ E. КАРТОЧКА ПО ЭТАЛОНУ ═════")
	var hud = main.get("hud")
	var smithy := Smithy.new()
	smithy.faction = F
	main.world_add(smithy)
	smithy.global_position = Vector3(-60.0, 0.0, 60.0)
	await pframes(3)
	hud.show_selection([smithy])
	await pframes(3)
	hud.forge_set_tab("spearman")
	await pframes(2)
	hud._show_forge_tip("spearman_1b")
	await pframes(2)
	var tip: Node = hud._forge_tip
	var texts: Array = []
	if tip != null and is_instance_valid(tip):
		_labels(tip, texts)
	var box: Node = tip.get_child(0) if tip != null and tip.get_child_count() > 0 else null
	var order: Array = []
	if box != null:
		for c in box.get_children():
			order.append(String(c.name))
	var ti: int = order.find("TipCost")
	var ei: int = order.find("TipEffect")
	var si: int = order.find("TipStatus")
	verdict("E1 порядок: название+иконка → цена → черта → эффект → статус",
		ti == 1 and ei > ti + 1 and si == order.size() - 1, str(order))
	var joined: String = " | ".join(texts)
	verdict("E2 «Стёганка», «Эффект: +2 к броне», статус «Изучено»",
		"Стёганка" in joined and "Эффект: +2 к броне" in joined and "Изучено" in joined, joined)
	verdict("E3 нет строк «Тип:» и «Нужно …»", not ("Тип:" in joined) and not ("Нужно" in joined), joined)
	hud._hide_forge_tip()
	await pframes(2)

	print("═════ F. ТАБЛИЦА СТАТОВ ПРИ НАВЕДЕНИИ (своих отрядов нет) ═════")
	var own_sq := 0
	for k in GameManager.squads:
		if int((GameManager.squads[k] as Dictionary).get("faction", -1)) == F \
				and not ((GameManager.squads[k] as Dictionary)["members"] as Array).is_empty():
			own_sq += 1
	print("  своих отрядов на карте: %d" % own_sq)
	var miss: Array = []
	var tabs_ok := 0
	for t in _Forge.UNIT_TABS:
		var tab: String = String(t)
		hud.forge_set_tab(tab)
		await pframes(1)
		var bad_tab := false
		for n in _Forge.tree(tab):
			var nid: String = String((n as Dictionary).get("id", ""))
			hud._show_forge_tip(nid)
			await get_tree().process_frame
			if not hud.stat_panel_shown():
				miss.append(nid)
				bad_tab = true
			hud._hide_forge_tip()
		if not bad_tab:
			tabs_ok += 1
	verdict("F1 таблица статов есть на каждом узле всех %d вкладок" % _Forge.UNIT_TABS.size(),
		miss.is_empty(), "нет таблицы: %s" % str(miss.slice(0, 8)))
	hud.forge_set_tab("spearman")
	await pframes(1)
	GameManager.reset_research()
	hud._rebuild_forge()
	hud._show_forge_tip("spearman_1b")
	await get_tree().process_frame
	var bar = hud._stat_bars.get("armor")
	var pv: float = float(bar.preview) if bar != null and is_instance_valid(bar) else -1.0
	verdict("F2 «Стёганка»: в строке брони предпросмотр +2", absf(pv - 2.0) < 0.01, "preview %.2f" % pv)
	hud._hide_forge_tip()
	hud._show_forge_tip("spearman_1d")
	await get_tree().process_frame
	verdict("F3 «Фаланга» (без прибавок к статам) — таблица всё равно стоит", hud.stat_panel_shown())
	# Снимок для глаз (оконный прогон: -- shot=<путь без .png>)
	var shot := ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("shot="):
			shot = String(a).substr(5)
	if shot != "":
		GameManager.reset_research()
		GameManager.finish_research(F, "spearman_1a")
		GameManager.finish_research(F, "spearman_1b")
		hud._rebuild_forge()
		for cell in ["1b", "2a", "2d"]:
			hud._show_forge_tip("spearman_" + cell)
			for _i in range(20):
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("%s_%s.png" % [shot, cell])
	hud._hide_forge_tip()
	_finish()
