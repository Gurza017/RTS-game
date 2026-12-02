extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД qa_boss_aura — АУРА СВИНОБОССА ВИДНА И ГОРН НА СТАРТ АТАКИ
## (ТЗ 24.11.2026, п. 5)
## ═══════════════════════════════════════════════════════════════════════════
##   A ПОДАВЛЕНИЕ ШТАНДАРТА — выделен носитель штандарта; отряд в его круге,
##     но в ауре босса, бонуса штандарта не получает и несёт красный «−»;
##     отряд вне ауры босса — бонус и зелёный «+».
##   B ФИОЛЕТОВЫЕ «+» — клич босса: над отрядами орды в ауре фиолетовые «+»,
##     отряд орды вне ауры — без значка; клич кончился — значков нет.
##   C ГОРН — старт атаки отряда орды (бой после паузы) даёт горн; повтор того
##     же боя — нет; второй старт в окне горна — без горна (не спамит); после
##     окна — горн; таран босса — горн; реплика игрока горн не глушит.
## Босс заморожен, такт его ауры зовёт стенд (детерминированно). Числа — из
## конфигов (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_boss_aura/Test.tscn

const F := Constants.FACTION_PLAYER
const GF := Constants.FACTION_GOBLIN
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _RCfg := preload("res://scripts/relic_config.gd")
const _RM := preload("res://scripts/RelicManager.gd")
const _PB := preload("res://scripts/entities/bosses/PigBoss.gd")

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _base: Vector3 = Vector3.ZERO
var _boss: Unit = null
var _boss_sid: int = 0

func _ready() -> void:
	load("res://scripts/perf_config.gd").boss_spawn_slice = false
	call_deferred("_run")
	get_tree().create_timer(300.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
		_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

var _done := false
func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_boss_aura: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[kind].instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	u.set_tick(false)
	return u

## Отряд одной шеренгой вдоль X (cols = n), заморожен
func _squad(kind: String, fac: int, at: Vector3, n: int, sp: float = 0.8) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in range(n):
		var u: Unit = _spawn(kind, fac, Vector3(at.x + (float(i) - float(n - 1) * 0.5) * sp, 0.0, at.z))
		GameManager.add_to_squad(sid, u)
	return sid

func _members(sid: int) -> Array:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return []
	var out: Array = []
	for m in (sq as Dictionary)["members"]:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _kill_sids(sids: Array) -> void:
	for s in sids:
		for u in _members(int(s)):
			(u as Unit).take_damage(1e12)

func _flat_spot(base: Vector3) -> Vector3:
	var best: Vector3 = base
	var best_h := 1e9
	for ix in range(-3, 4):
		for iz in range(-3, 4):
			var p := Vector3(base.x + float(ix) * 12.0, 0.0, base.z + float(iz) * 12.0)
			var h := 0.0
			for d in [Vector3.ZERO, Vector3(40.0, 0.0, 0.0), Vector3(-40.0, 0.0, 0.0),
					Vector3(0.0, 0.0, 40.0), Vector3(0.0, 0.0, -40.0)]:
				var q: Vector3 = p + (d as Vector3)
				h = maxf(h, absf(GameManager.get_terrain_height(q.x, q.z)))
				if GameManager.is_water(q.x, q.z) or GameManager.is_cliff(q.x, q.z):
					h = 1e9
			if h < best_h:
				best_h = h
				best = p
	return best

func _spawn_boss(at: Vector3) -> void:
	GameManager.pig_boss_fallen = false
	_boss_sid = int(main.spawn_boss_squad(at))
	_boss = null
	for m in _members(_boss_sid):
		if (m as Unit).is_pig_boss():
			_boss = m
	for m in _members(_boss_sid):
		(m as Unit).set_tick(false)

## Такт ауры босса N раз с паузой (босс заморожен — зовём сами)
func _aura_ticks(n: int) -> void:
	for _i in range(n):
		_boss._tick_aura()
		await pframes(15)

func _run() -> void:
	seed(4242)
	_Opt.horde_edge_entry = false
	_Opt.boss_hit_run = false
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for _i in range(8):
		await get_tree().process_frame
	for k in ["enemy_ai", "goblin_ai", "cav_commander", "pig_boss_cmd", "assault_event"]:
		var n = main.get(k)
		if n != null and is_instance_valid(n):
			(n as Node).set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	await pframes(4)
	for n in get_tree().get_nodes_in_group("all_units"):
		if is_instance_valid(n) and n is Unit:
			(n as Unit).set_tick(false)
	GameManager.troll_lair = null
	GameManager.pop_limit_enabled = false
	_base = _flat_spot(Vector3(-40.0, 0.0, -30.0))
	main._clear_area_of_resources(_base, 90.0)
	if main.has_method("_clear_trees"):
		main._clear_trees(_base, 90.0)
	await pframes(6)
	print("  площадка (%.0f, %.0f)" % [_base.x, _base.z])
	await _a_standard()
	await _b_ally_icons()
	await _c_horn()
	_finish()

# ═════════════════════════════════════════════════════════════════════════════
func _a_standard() -> void:
	print("\n═════ A. АУРА БОССА ПОДАВЛЯЕТ ШТАНДАРТ ЛЮДЕЙ ═════")
	var rm: Node = GameManager.relic_mgr()
	var sm = main.selection_manager
	# Носитель на площадке, сосед в круге штандарта ур. 1 по обе стороны:
	# один ближе к боссу (в его ауре), другой — дальше BOSS_AURA_R
	var rr: float = _RCfg.aura_radius(1)
	var carrier: int = _squad("spearman", F, _base, 5)
	var n_in: int = _squad("spearman", F, _base + Vector3(0, 0, rr * 0.85), 5)
	var n_out: int = _squad("spearman", F, _base + Vector3(0, 0, -rr * 0.6), 5)
	# Босс по +Z: n_in в ауре, носитель и n_out — за её кромкой
	var bz: float = rr * 0.85 + _GobCfg.BOSS_AURA_R * 0.8
	_spawn_boss(_base + Vector3(0, 0, bz))
	if _boss == null:
		verdict("A0 босс для блока A", false)
		return
	await pframes(4)
	rm.grant_to_squad(carrier, true)
	sm.select_units(_members(carrier))
	await _aura_ticks(6)
	var mi: Unit = _members(n_in)[0]
	var mo: Unit = _members(n_out)[0]
	verdict("A1 сосед у босса подавлен (%.1f м), дальний — нет (%.1f м)" % [
		_xz(mi.global_position, _boss.global_position), _xz(mo.global_position, _boss.global_position)],
		mi.suppressed() and not mo.suppressed())
	var lv_in: int = int(rm.aura_level_on(mi))
	var lv_out: int = int(rm.aura_level_on(mo))
	verdict("A2 бонус штандарта у подавленного не действует (ур. %d), у дальнего действует (ур. %d)" % [lv_in, lv_out],
		lv_in == 0 and lv_out >= 1)
	var icons: int = int(rm.aura_view_icons)
	var sup_icons: int = int(rm.aura_view_icons_suppressed)
	verdict("A3 значков над отрядами в круге %d, из них красных «−» %d (ждём 3 и 1)" % [icons, sup_icons],
		icons == 3 and sup_icons == 1)
	var red := 0
	var green := 0
	for k in range(icons):
		var lab: Label3D = rm._icons[k]
		if lab.text == _RM.AURA_ICON_SUP_TEXT and lab.modulate.r > 0.8 and lab.modulate.g < 0.4:
			red += 1
		elif lab.text == "+" and lab.modulate.g > 0.8 and lab.modulate.r < 0.5:
			green += 1
	verdict("A4 вид значков: красных «−» %d, зелёных «+» %d" % [red, green], red == 1 and green == 2)
	# Босс ушёл — подавление спадает, бонус и зелёный «+» возвращаются
	_boss.global_position = _base + Vector3(200.0, 0.0, 200.0)
	_boss.sync_row()
	await pframes(int(ceil(float(_GobCfg.BOSS_AURA_HOLD_MS) / 1000.0 * 60.0)) + 60)
	verdict("A5 босс ушёл: бонус вернулся (ур. %d), красных «−» %d" % [int(rm.aura_level_on(mi)), int(rm.aura_view_icons_suppressed)],
		not mi.suppressed() and int(rm.aura_level_on(mi)) >= 1 and int(rm.aura_view_icons_suppressed) == 0)
	sm._clear_selection()
	_kill_sids([carrier, n_in, n_out, _boss_sid])
	await pframes(20)

# ═════════════════════════════════════════════════════════════════════════════
func _b_ally_icons() -> void:
	print("\n═════ B. ФИОЛЕТОВЫЕ «+» НАД ОРДОЙ ПОД КЛИЧЕМ ═════")
	var spot: Vector3 = _base + Vector3(60.0, 0.0, 0.0)
	_spawn_boss(spot)
	if _boss == null:
		verdict("B0 босс для блока B", false)
		return
	var g_in: int = _squad("goblin_spearman", GF, spot + Vector3(_GobCfg.BOSS_AURA_R * 0.5, 0, 0), 5)
	var g_out: int = _squad("goblin_spearman", GF, spot + Vector3(_GobCfg.BOSS_AURA_R * 2.5, 0, 0), 5)
	await pframes(4)
	_boss._tick_aura()
	verdict("B1 без клича фиолетовых «+» нет (%d)" % int(_boss.ally_icons_shown), int(_boss.ally_icons_shown) == 0)
	_boss._cry_ready_ms = 0
	var ok: bool = _boss.screech()
	await pframes(2)
	var shown: int = int(_boss.ally_icons_shown)
	var marked: Dictionary = _boss._ally_sids
	verdict("B2 клич: фиолетовые «+» над отрядами орды в ауре (%d), отряд в ауре отмечен, дальний — нет" % shown,
		ok and shown >= 1 and marked.has(g_in) and not marked.has(g_out))
	var purple := 0
	for k in range(shown):
		var lab: Label3D = _boss._ally_icons[k]
		if lab.visible and lab.text == "+" and lab.modulate.b > 0.8 and lab.modulate.r > 0.5 and lab.modulate.g < 0.5:
			purple += 1
	verdict("B3 значки фиолетовые в цвет ауры: %d из %d" % [purple, shown], shown > 0 and purple == shown)
	# Клич кончился — значков нет
	_boss._cry_until_ms = Unit.now_ms
	_boss._tick_aura()
	verdict("B4 клич кончился — фиолетовых «+» нет (%d)" % int(_boss.ally_icons_shown), int(_boss.ally_icons_shown) == 0)
	_kill_sids([g_in, g_out, _boss_sid])
	await pframes(20)

# ═════════════════════════════════════════════════════════════════════════════
func _horn_gap_reset() -> void:
	AudioManager._voice_last["horde_horn"] = -999.0

func _c_horn() -> void:
	print("\n═════ C. ГОРН НА СТАРТ АТАКИ ═════")
	var gai = main.get("goblin_ai")
	if gai == null or not is_instance_valid(gai):
		verdict("C0 вожак орды есть", false)
		return
	var spot: Vector3 = _base + Vector3(-60.0, 0.0, 0.0)
	var s1: int = _squad("goblin_spearman", GF, spot, 4)
	var s2: int = _squad("goblin_spearman", GF, spot + Vector3(0, 0, 10), 4)
	var s3: int = _squad("goblin_spearman", GF, spot + Vector3(0, 0, 20), 4)
	await pframes(2)
	# РАЗВОРОТ 25.11.2026 (вечер, п. 7): горн на каждый отряд снят (horn_sparse).
	# C1-C7 проверяют прежний путь при выключенной ручке, C8-C10 — новый
	_Opt.horn_sparse = false
	gai._combat_seen.clear()
	_horn_gap_reset()
	var p0: int = AudioManager.horn_attack_played
	var a0: int = int(gai.attack_starts)
	GameManager.squads[s1]["last_hit_ms"] = Unit.game_ms()
	await pframes(2)
	gai._attack_horn_tick()
	verdict("C1 отряд орды вступил в бой — старт атаки и горн (стартов +%d, горнов +%d)" % [
		int(gai.attack_starts) - a0, AudioManager.horn_attack_played - p0],
		int(gai.attack_starts) == a0 + 1 and AudioManager.horn_attack_played == p0 + 1)
	GameManager.squads[s1]["last_hit_ms"] = Unit.game_ms()
	await pframes(2)
	_horn_gap_reset()
	gai._attack_horn_tick()
	verdict("C2 тот же бой продолжается — не новый старт (стартов %d)" % (int(gai.attack_starts) - a0),
		int(gai.attack_starts) == a0 + 1 and AudioManager.horn_attack_played == p0 + 1)
	# Второй отряд вступил сразу после горна — окно горна не даёт спама
	AudioManager.play_horn()
	var p1: int = AudioManager.horn_attack_played
	GameManager.squads[s2]["last_hit_ms"] = Unit.game_ms()
	await pframes(2)
	gai._attack_horn_tick()
	var gap: float = float((AudioManager.VOICE_LIMITS["horde_horn"] as Dictionary)["gap"])
	verdict("C3 второй старт в окне горна (%.0f с) — старт учтён, горна нет" % gap,
		int(gai.attack_starts) == a0 + 2 and AudioManager.horn_attack_played == p1)
	verdict("C4 окно горна на всю орду 8-12 с (%.1f)" % gap, gap >= 8.0 and gap <= 12.0)
	# Окно прошло — следующий старт с горном; реплика игрока перед ним не глушит
	_horn_gap_reset()
	AudioManager.play_voice("mass_march")
	GameManager.squads[s3]["last_hit_ms"] = Unit.game_ms()
	await pframes(2)
	gai._attack_horn_tick()
	verdict("C5 после окна новый старт — горн, реплика игрока за миг до него не глушит",
		int(gai.attack_starts) == a0 + 3 and AudioManager.horn_attack_played == p1 + 1)
	# Таран босса — старт атаки босса
	_spawn_boss(spot + Vector3(30.0, 0.0, 0.0))
	var foe: int = _squad("spearman", F, spot + Vector3(45.0, 0.0, 0.0), 5)
	await pframes(3)
	if _boss == null:
		verdict("C6 босс для тарана", false)
	else:
		_horn_gap_reset()
		_boss._ram_ready_ms = 0
		var p2: int = AudioManager.horn_attack_played
		var ok: bool = _boss.ram_begin(foe)
		verdict("C6 таран Свинобосса — горн (%s, горнов +%d)" % [str(ok), AudioManager.horn_attack_played - p2],
			ok and AudioManager.horn_attack_played == p2 + 1)
	# Ручка horde_attack_horn=false: старта нет
	_Opt.horde_attack_horn = false
	gai._combat_seen.clear()
	_horn_gap_reset()
	var a3: int = int(gai.attack_starts)
	GameManager.squads[s1]["last_hit_ms"] = Unit.game_ms()
	await pframes(2)
	gai._attack_horn_tick()
	verdict("C7 ручка horde_attack_horn=false — горна на старт атаки нет", int(gai.attack_starts) == a3)
	_Opt.horde_attack_horn = true
	# ── ГОРН ТОЧЕЧНО (horn_sparse) ──
	_Opt.horde_attack_horn = true
	_Opt.horn_sparse = true
	gai._combat_seen.clear()
	gai._horn_last = -1000.0
	gai._horn_acc = 0
	gai._horn_any_combat = gai.clock          # бой шёл только что — передышки нет
	_horn_gap_reset()
	var q0: int = AudioManager.horn_attack_played
	GameManager.squads[s1]["last_hit_ms"] = Unit.game_ms()
	await pframes(2)
	gai._attack_horn_tick()
	verdict("C8 одиночный отряд вступил в бой без передышки — горна нет (+%d)" % (AudioManager.horn_attack_played - q0),
		AudioManager.horn_attack_played == q0)
	var many: Array = []
	for k in range(5):
		many.append(_squad("goblin_spearman", GF, spot + Vector3(-12.0, 0, float(k) * 8.0), 3))
	await pframes(2)
	for sx in many:
		GameManager.squads[sx]["last_hit_ms"] = Unit.game_ms()
	await pframes(2)
	_horn_gap_reset()
	gai._attack_horn_tick()
	verdict("C9 пять отрядов вступили разом — один горн (+%d)" % (AudioManager.horn_attack_played - q0),
		AudioManager.horn_attack_played == q0 + 1, AudioManager.horn_attack_last)
	gai._combat_seen.clear()
	gai._horn_last = -1000.0
	gai._horn_acc = 0
	gai._horn_any_combat = gai.clock - gai.HORN_LULL_SEC - 1.0
	_horn_gap_reset()
	GameManager.squads[s2]["last_hit_ms"] = Unit.game_ms()
	for sx in many:
		GameManager.squads[sx]["last_hit_ms"] = 0
	GameManager.squads[s1]["last_hit_ms"] = 0
	await pframes(2)
	gai._attack_horn_tick()
	verdict("C10 бой после передышки — горн и от одного отряда (+%d)" % (AudioManager.horn_attack_played - q0),
		AudioManager.horn_attack_played == q0 + 2, AudioManager.horn_attack_last)
	_kill_sids(many)
	_kill_sids([s1, s2, s3, foe, _boss_sid])
	await pframes(10)
