extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ТУМБЛЕР МОНАХА И НОВЫЕ РОДА ВОЙСК (ТЗ 09.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
##   A. «Играть без монаха»: найм закрыт воротами, вкладки кузницы нет,
##      снятая галочка возвращает монаха (исходное значение восстанавливается)
##   B. Двуручник, всадник, катапульта: сцена есть, ленты цвета стороны
##      собраны (idle/walk/attack), числа из конфига, найм в здании
##   C. Двуручник: взмах задевает нескольких врагов перед собой
##   D. Всадник: с разгона бьёт стоящий строй
##   E. Катапульта: ядро долетает и бьёт ПО ПЛОЩАДИ (больше одной жертвы)
##   F. Катапульта по постройке: урон × building_mult
##   L. Численность 30 и широкий фронт по роду (ТЗ 11.11.2026)
##   M. Катапульта: доворот корпуса перед броском, угол в базисе слота
## Числа — из конфига (правило 10), ожидание — физкадрами (правило 11).
## Запуск: godot --headless --path . res://qa_new_units/Test.tscn

const _UStats := preload("res://scripts/unit_stats_config.gd")
const _GS := preload("res://scripts/game_settings.gd")
const _Forge := preload("res://scripts/forge_config.gd")
const _Stone := preload("res://scripts/units/CatapultStone.gd")
const _OptT := preload("res://scripts/perf_config.gd")
const SWORD := "res://scenes/units/Swordsman.tscn"
const HORSE := "res://scenes/units/Horseman.tscn"
const CATA := "res://scenes/units/Catapult.tscn"
const SPEAR := "res://scenes/units/Spearman.tscn"
const ARCHER := "res://scenes/units/Archer.tscn"

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _no_monk0: bool = true

func _ready() -> void:
	call_deferred("_run")
	var t := get_tree().create_timer(300.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 300 с")
		_finish())

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	_GS.set_no_monk(_no_monk0)
	print("\n═════ ИТОГ qa_new_units: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(path: String, fac: int, at: Vector3) -> Unit:
	var u: Unit = load(path).instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

func _squad(path: String, fac: int, kind: String, at: Vector3, n: int, cols: int,
		gap: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3((float(i % cols) - float(cols - 1) * 0.5) * gap, 0.0,
			float(i / cols) * gap)
		var u := _spawn(path, fac, p)
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		men.append(u)
	return men

func _freeze(men: Array, hp_mult: float = 1.0) -> void:
	for u in men:
		(u as Unit).set_tick(false)
		(u as Unit).max_health *= hp_mult
		(u as Unit).current_health = (u as Unit).max_health

func _kill_all(men: Array) -> void:
	for u in men:
		if is_instance_valid(u) and not (u as Unit).is_dead():
			(u as Unit).take_damage(1e9)

func _damaged(men: Array) -> int:
	var n := 0
	for u in men:
		if not is_instance_valid(u) or (u as Unit).is_dead() \
				or (u as Unit).current_health < (u as Unit).max_health - 0.01:
			n += 1
	return n

func _run() -> void:
	_no_monk0 = _GS.no_monk()
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(8)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	GameManager.world_bounds_enabled = false
	await pframes(4)
	await _check_monk()
	await _check_units()
	await _check_sweep()
	await _check_horse()
	await _check_catapult()
	await _check_catapult_building()
	await _check_forge()
	await _check_castle_tech()
	await _check_catapult_extras()
	await _check_charge_14()
	await _check_sword_rage()
	await _check_wide_front()
	# Блок M стережёт прежний поворот корпуса (разворот ТЗ 11.11, четвёртое
	# письмо: по умолчанию — только зеркало) — гоняется без ручки
	_OptT.catapult_flip_only = false
	await _check_catapult_turn()
	_OptT.catapult_flip_only = true
	await _check_catapult_flip()
	_finish()

# ═════════════════════════════════════════════════════════════════════════════
# K. «ЯРОСТНАЯ АТАКА» ДВУРУЧНИКА (ТЗ 09.11.2026, третье письмо)
# ═════════════════════════════════════════════════════════════════════════════
## Тот же путь, что у мечника: узел swordsman_1d, GameManager.squad_start_rage
## с откатом на отряд, серия быстрых взмахов с чередованием обычный/мощный,
## самозапуск на первом ударе, после серии — обычный темп и конец рывка.
## Числа — из конфига (rage_hits, rage_cd_mult), ожидание — физкадрами
func _check_sword_rage() -> void:
	print("\n═════ K. ДВУРУЧНИК: «ЯРОСТНАЯ АТАКА» ═════")
	var rnode: String = GameManager.rage_node_of("swordsman")
	verdict("K0 узел ярости у двуручника заведён (swordsman_1d, способность отряда)",
		rnode == "swordsman_1d" and GameManager.is_rage_node(rnode)
		and bool(_Forge.get_node(rnode).get("is_unit_ability", false)),
		"узел «%s»" % rnode)
	var p0 := Vector3(-800.0, 0.0, -1100.0)
	var foes := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0, 6, 3, 0.7)
	_freeze(foes, 200.0)
	var men := _squad(SWORD, Constants.FACTION_PLAYER, "swordsman", p0 + Vector3(0.0, 0.0, -3.0), 3, 3, 1.0)
	var sid: int = (men[0] as Unit).squad_id
	await pframes(4)
	# Узел может быть уже исследован прошлым блоком (G) — способность даётся
	# отряду явно, как в qa_tz1023 G
	(GameManager.squads[sid] as Dictionary)["abilities"] = {rnode: true}
	var ok1: bool = GameManager.squad_start_rage(sid, false)
	var ok2: bool = GameManager.squad_start_rage(sid, false)
	verdict("K1 с узлом — да; повтор сразу — нет (откат на отряд)",
		ok1 and not ok2 and GameManager.squad_rage_cd_frac(sid) > 0.9,
		"%s / %s, откат %.2f" % [ok1, ok2, GameManager.squad_rage_cd_frac(sid)])
	var all_on := true
	for u in men:
		if not bool((u as Unit).call("rage_active")):
			all_on = false
	verdict("K2 приём включён у каждого бойца отряда", all_on)
	var s := men[0] as Unit
	var hits_total: int = int(s.call("rage_hits_total"))
	var cd_rage: float = s._effective_cooldown()
	s.command_attack(foes[1], true, false, true)
	for u in men:
		if u != s:
			(u as Unit).command_attack(foes[1], true, false, true)
	var t_first: int = -1
	var t_last: int = -1
	var sweeps0: int = int(s.get("sweeps"))
	for k in range(60 * 40):
		await get_tree().physics_frame
		if not is_instance_valid(s) or s.is_dead():
			break
		var done: int = int(s.get("rage_hits_done"))
		if done >= 1 and t_first < 0:
			t_first = k
		if done >= hits_total:
			t_last = k
			break
	var done_n: int = int(s.get("rage_hits_done")) if is_instance_valid(s) else -1
	var strong_n: int = int(s.get("rage_strong_done")) if is_instance_valid(s) else -1
	verdict("K3 серия выбита целиком (%d взмахов)" % hits_total, done_n >= hits_total,
		"взмахов %d" % done_n)
	verdict("K4 чередование: мощных — половина серии", strong_n == hits_total / 2,
		"мощных %d из %d" % [strong_n, done_n])
	var cd_base: float = s._effective_cooldown() if is_instance_valid(s) else 0.0
	verdict("K5 перезарядка в серии короче обычной (конфиг rage_cd_mult)",
		cd_rage < cd_base * 0.75 and cd_base > 0.0,
		"в серии %.2f с, обычная %.2f с" % [cd_rage, cd_base])
	if t_first >= 0 and t_last > t_first:
		var span: float = float(t_last - t_first) / 60.0
		var expect_full: float = cd_base * float(hits_total - 1)
		verdict("K6 серия быстрее обычного темпа", span < expect_full * 0.8,
			"%d взмахов за %.1f с (обычным темпом %.1f с)" % [hits_total, span, expect_full])
	else:
		verdict("K6 серия быстрее обычного темпа", false, "первый %d, последний %d" % [t_first, t_last])
	verdict("K7 взмах по соседям в серии работает", is_instance_valid(s) and int(s.get("sweeps")) > sweeps0)
	# Конец рывка разбирает визуальный тик — ждём кадры отрисовки
	await frames(6)
	await pframes(6)
	verdict("K8 после серии приём выключен, конец рывка разобран",
		is_instance_valid(s) and not bool(s.call("rage_active")) and not bool(s.get("_rush_pending")))
	_kill_all(men)
	await pframes(10)
	# Самозапуск: новый отряд с узлом входит в бой — приём стартует сам, один раз
	var men2 := _squad(SWORD, Constants.FACTION_PLAYER, "swordsman", p0 + Vector3(0.0, 0.0, -4.0), 3, 3, 1.0)
	var sid2: int = (men2[0] as Unit).squad_id
	(GameManager.squads[sid2] as Dictionary)["abilities"] = {rnode: true}
	await pframes(3)
	var a0: int = GameManager.rage_auto_starts
	for u in men2:
		(u as Unit).command_attack(foes[1], true, false, true)
	for _k in range(60 * 12):
		await get_tree().physics_frame
		if GameManager.rage_auto_starts > a0:
			break
	verdict("K9 самозапуск на первом ударе, один на откат",
		GameManager.rage_auto_starts - a0 == 1 and GameManager.squad_rage_cd_frac(sid2) > 0.0,
		"запусков %d" % (GameManager.rage_auto_starts - a0))
	_kill_all(men2)
	_kill_all(foes)
	await pframes(10)

# ═════════════════════════════════════════════════════════════════════════════
func _castle(fac: int) -> Building:
	for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
		if b is Castle and (b as Castle).is_stronghold() and not (b as Building).is_dead():
			return b as Building
	return null

func _check_monk() -> void:
	print("\n═════ A. ИГРА БЕЗ МОНАХА ═════")
	# В стенде крепость игрока ещё не поставлена (её ставит игрок кликом) —
	# ставим свою, тем же путём, что qa_bldattack
	if _castle(Constants.FACTION_PLAYER) == null:
		var cs: Building = load("res://scripts/Castle.gd").new()
		cs.faction = Constants.FACTION_PLAYER
		main.world_add(cs)
		cs.global_position = Vector3(-1150.0, GameManager.get_terrain_height(-1150.0, -1150.0), -1150.0)
		await frames(5)
	var castle := _castle(Constants.FACTION_PLAYER)
	verdict("A0 у игрока есть крепость", castle != null)
	ResourceManager.add_resource(Constants.FACTION_PLAYER, Constants.RESOURCE_WOOD, 50000.0)
	ResourceManager.add_resource(Constants.FACTION_PLAYER, Constants.RESOURCE_GOLD, 50000.0)
	ResourceManager.add_resource(Constants.FACTION_PLAYER, Constants.RESOURCE_FOOD, 50000.0)
	_GS.set_no_monk(true)
	verdict("A1 вкладки монаха в кузнице нет", not _Forge.visible_tabs().has("monk"))
	verdict("A2 pop_allows монаха — нет",
		not GameManager.pop_allows(Constants.FACTION_PLAYER, "monk"))
	if castle != null:
		var q0: int = castle.production_queue.size()
		var ok: bool = castle.train_from_config("monk")
		verdict("A3 заказ монаха в крепости отклонён", not ok and castle.production_queue.size() == q0)
	_GS.set_no_monk(false)
	verdict("A4 галочка снята — вкладка монаха вернулась", _Forge.visible_tabs().has("monk"))
	if castle != null:
		var ok2: bool = castle.train_from_config("monk")
		verdict("A5 галочка снята — монаха можно заказать", ok2)
		if ok2:
			castle.cancel_order("monk")
	_GS.set_no_monk(true)

func _check_units() -> void:
	print("\n═════ B. НОВЫЕ РОДА: СЦЕНЫ, ЛЕНТЫ, КОНФИГ, НАЙМ ═════")
	var p0 := Vector3(-1100.0, 0.0, -1100.0)
	var i := 0
	for spec in [["swordsman", SWORD], ["horseman", HORSE], ["catapult", CATA]]:
		var uid: String = spec[0]
		verdict("B0 %s: сцена зарегистрирована" % uid, Building.can_spawn(uid))
		var u := _spawn(String(spec[1]), Constants.FACTION_PLAYER, p0 + Vector3(i * 6.0, 0, 0))
		i += 1
		await pframes(3)
		var asp := u._active_sprite as AnimatedSprite3D
		var anims_ok: bool = asp != null and asp.sprite_frames != null \
			and asp.sprite_frames.has_animation("idle") \
			and asp.sprite_frames.has_animation("walk") \
			and asp.sprite_frames.has_animation("attack")
		verdict("B1 %s: ленты idle/walk/attack собраны" % uid, anims_ok)
		if asp != null:
			verdict("B2 %s: ноги на земле (центр спрайта выше нуля)" % uid,
				asp.position.y > 0.1, "y=%.2f" % asp.position.y)
		var hp_cfg: float = _UStats.stat(uid, "health", 0.0)
		verdict("B3 %s: запас из конфига" % uid, u.max_health >= hp_cfg - 0.01,
			"%.0f (конфиг %.0f)" % [u.max_health, hp_cfg])
		verdict("B4 %s: stat_id" % uid, u.stat_id == uid)
		_kill_all([u])
	# Найм по зданиям (ТЗ 09.11.2026, второе письмо): двуручник — бараки,
	# всадник — конюшня, катапульта — осадная мастерская
	verdict("B5 двуручник — в бараках, всадник — в конюшне",
		not _UStats.train_cfg("barracks", "swordsman").is_empty()
		and not _UStats.train_cfg("stable", "horseman").is_empty()
		and _UStats.train_cfg("barracks", "horseman").is_empty())
	verdict("B6 катапульта — в осадной мастерской, не в крепости",
		not _UStats.train_cfg("siege_workshop", "catapult").is_empty()
		and _UStats.train_cfg("castle", "catapult").is_empty())
	var ws: Building = load("res://scripts/SiegeWorkshop.gd").new()
	ws.faction = Constants.FACTION_PLAYER
	main.world_add(ws)
	ws.global_position = Vector3(-1080.0, 0.0, -1000.0)
	await frames(2)
	var ok: bool = ws.train_from_config("catapult")
	verdict("B7 мастерская принимает заказ катапульт", ok)
	if ok:
		ws.cancel_order("catapult")
	ws.queue_free()
	verdict("B8 размер отрядов", _UStats.squad_size("swordsman") > 1
		and _UStats.squad_size("horseman") > 1 and _UStats.squad_size("catapult") >= 1)

func _check_sweep() -> void:
	print("\n═════ C. ДВУРУЧНИК: ВЗМАХ ПО НЕСКОЛЬКИМ ═════")
	var p0 := Vector3(-1050.0, 0.0, -1100.0)
	# Тесная кучка врагов прямо перед двуручником
	var foes := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0, 6, 3, 0.7)
	_freeze(foes, 20.0)
	var s := _spawn(SWORD, Constants.FACTION_PLAYER, p0 + Vector3(0.0, 0.0, -3.0))
	await pframes(4)
	s.command_attack(foes[1], true, false, true)
	var sweeps0: int = int(s.get("sweeps"))
	for _k in range(60 * 15):
		await get_tree().physics_frame
		if not is_instance_valid(s) or s.is_dead():
			break
		if int(s.get("swept_total")) >= 2:
			break
	var dmg_n: int = _damaged(foes)
	verdict("C1 взмах состоялся", is_instance_valid(s) and int(s.get("sweeps")) > sweeps0,
		"взмахов %d" % (int(s.get("sweeps")) if is_instance_valid(s) else -1))
	verdict("C2 задеты несколько врагов", dmg_n >= 2, "ранено %d из %d" % [dmg_n, foes.size()])
	_kill_all(foes)
	_kill_all([s])

func _check_horse() -> void:
	print("\n═════ D. ВСАДНИК: РАЗГОН И УДАР ═════")
	var p0 := Vector3(-1000.0, 0.0, -1100.0)
	var foes := _squad(ARCHER, Constants.FACTION_ENEMY, "archer", p0, 6, 3, 0.8)
	_freeze(foes, 5.0)
	var h := _spawn(HORSE, Constants.FACTION_PLAYER, p0 + Vector3(0.0, 0.0, -26.0))
	await pframes(4)
	h.command_attack(foes[1], true, true, true)
	var t_hit: int = -1
	for k in range(60 * 20):
		await get_tree().physics_frame
		if not is_instance_valid(h) or h.is_dead():
			break
		if _damaged(foes) > 0:
			t_hit = k
			break
	verdict("D1 всадник доскакал и ударил", t_hit >= 0, "физкадр %d" % t_hit)
	if t_hit >= 0:
		verdict("D2 быстрее пехоты: 26 м меньше чем за 9 с", t_hit < 60 * 9, "%.1f с" % (t_hit / 60.0))
	_kill_all(foes)
	_kill_all([h])

func _check_catapult() -> void:
	print("\n═════ E. КАТАПУЛЬТА: ЯДРО ПО ПЛОЩАДИ ═════")
	var p0 := Vector3(-950.0, 0.0, -1100.0)
	var foes := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0, 9, 3, 0.8)
	_freeze(foes, 20.0)
	var c := _spawn(CATA, Constants.FACTION_PLAYER, p0 + Vector3(0.0, 0.0, -22.0))
	await pframes(4)
	await _no_stones()
	var landed0: int = _Stone.landed_total
	c.command_attack(foes[4], true, false, true)
	for _k in range(60 * 30):
		await get_tree().physics_frame
		if _Stone.landed_total > landed0:
			break
	verdict("E1 ядро выпущено и упало", _Stone.landed_total > landed0,
		"бросков %d" % int(c.get("shots_fired")))
	await pframes(2)
	var dmg_n: int = _damaged(foes)
	verdict("E2 урон по площади: задето больше одного", dmg_n >= 2,
		"ранено %d из %d, жертв ядра %d" % [dmg_n, foes.size(), _Stone.last_victims])
	verdict("E3 катапульта не пошла в рукопашную",
		is_instance_valid(c) and c.global_position.distance_to(p0) > 10.0,
		"%.1f м" % c.global_position.distance_to(p0))
	_kill_all(foes)
	_kill_all([c])

## Ядро прошлого блока, ещё летящее, засчиталось бы за своё: ждём пустого неба
func _no_stones() -> void:
	for _k in range(60 * 10):
		if get_tree().get_nodes_in_group("catapult_stones").is_empty():
			return
		await get_tree().physics_frame

func _check_catapult_building() -> void:
	print("\n═════ F. КАТАПУЛЬТА ПО ПОСТРОЙКЕ ═════")
	var bld := _castle(Constants.FACTION_ENEMY)
	if bld == null:
		verdict("F0 у противника есть крепость", false)
		return
	bld.max_health *= 10.0
	bld.current_health = bld.max_health
	var bp: Vector3 = bld.global_position
	var away := Vector3(1.0, 0.0, 0.0)
	var c := _spawn(CATA, Constants.FACTION_PLAYER, bp + away * 26.0)
	await pframes(4)
	var hp0: float = bld.current_health
	await _no_stones()
	var landed0: int = _Stone.landed_total
	c.command_attack(bld, true, false, true)
	for _k in range(60 * 40):
		await get_tree().physics_frame
		if _Stone.landed_total > landed0:
			break
	await pframes(2)
	var lost: float = hp0 - bld.current_health
	var expect: float = _UStats.stat("catapult", "attack_1", 0.0) * _UStats.stat("catapult", "building_mult", 1.0)
	verdict("F1 ядро упало у крепости", _Stone.landed_total > landed0)
	verdict("F2 урон по постройке ≈ удар × building_mult", lost >= expect * 0.9,
		"снято %.0f, ждали ≥ %.0f" % [lost, expect * 0.9])
	_kill_all([c])

# ═════════════════════════════════════════════════════════════════════════════
# G. КУЗНИЦА НОВЫХ РОДОВ — последним блоком: изученное не откатывается
func _check_forge() -> void:
	print("\n═════ G. КУЗНИЦА: ДРЕВА НОВЫХ РОДОВ ═════")
	var want: int = _Forge.ROWS * _Forge.COLS.size()
	var bad: Array = []
	for uid in ["swordsman", "horseman", "catapult"]:
		if not (uid in _Forge.UNIT_TABS) or not (uid in _Forge.visible_tabs()) 				or _Forge.tree(uid).size() != want:
			bad.append(uid)
	verdict("G1 у трёх родов есть вкладка и полная сетка", bad.is_empty(), str(bad))
	var pf: int = Constants.FACTION_PLAYER
	var sum := {"swordsman": 0.0, "horseman": 0.0, "catapult": 0.0}
	var key := {"swordsman": "bonus_sweep_targets", "horseman": "bonus_charge", "catapult": "bonus_splash_radius"}
	for uid in sum.keys():
		for n in _Forge.tree(String(uid)):
			var d: Dictionary = n
			sum[uid] += float(d.get(String(key[uid]), 0.0))
			GameManager.finish_research(pf, String(d["id"]))
	var got_ok := true
	var det := ""
	for uid in sum.keys():
		var g: float = GameManager.unit_bonus(pf, String(uid), String(key[uid]))
		det += "%s %s=%.2f/%.2f " % [uid, key[uid], g, sum[uid]]
		if sum[uid] <= 0.0 or not is_equal_approx(g, float(sum[uid])):
			got_ok = false
	verdict("G2 изученное копится особым ключом рода", got_ok, det)
	# Катапульта: радиус и множитель по постройкам выросли в самом ядре
	var p0 := Vector3(-900.0, 0.0, -1100.0)
	var foes := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0, 9, 3, 0.7)
	_freeze(foes, 20.0)
	var c := _spawn(CATA, Constants.FACTION_PLAYER, p0 + Vector3(0.0, 0.0, -22.0))
	await pframes(4)
	await _no_stones()
	var landed0: int = _Stone.landed_total
	c.command_attack(foes[4], true, false, true)
	for _k in range(60 * 30):
		await get_tree().physics_frame
		if _Stone.landed_total > landed0:
			break
	var r_want: float = _UStats.stat("catapult", "splash_radius", 0.0) + float(sum["catapult"])
	var m_want: float = _UStats.stat("catapult", "building_mult", 0.0) 		+ GameManager.unit_bonus(pf, "catapult", "bonus_siege")
	verdict("G3 ядро несёт радиус и осадный множитель кузницы",
		_Stone.landed_total > landed0 and is_equal_approx(_Stone.last_splash_r, r_want)
			and is_equal_approx(_Stone.last_bld_mult, m_want),
		"радиус %.2f (ждали %.2f), ×%.2f (ждали ×%.2f)" % [_Stone.last_splash_r, r_want,
			_Stone.last_bld_mult, m_want])
	_kill_all(foes)
	_kill_all([c])
	# Двуручник: взмах задевает больше прежнего потолка (sweep_max − 1)
	var foes2 := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0 + Vector3(40.0, 0.0, 0.0), 12, 4, 0.55)
	_freeze(foes2, 20.0)
	var s := _spawn(SWORD, Constants.FACTION_PLAYER, p0 + Vector3(40.0, 0.0, -2.6))
	await pframes(4)
	s.command_attack(foes2[1], true, false, true)
	var base_cap: int = int(_UStats.stat("swordsman", "sweep_max", 3.0)) - 1
	for _k in range(60 * 15):
		await get_tree().physics_frame
		if not is_instance_valid(s) or s.is_dead():
			break
		if int(s.get("sweep_best")) > base_cap:
			break
	var best: int = int(s.get("sweep_best")) if is_instance_valid(s) else -1
	verdict("G4 взмах с кузницей задевает больше %d соседей" % base_cap, best > base_cap,
		"лучший взмах %d" % best)
	_kill_all(foes2)
	_kill_all([s])


# ═════════════════════════════════════════════════════════════════════════════
## H. Улучшения замка (ТЗ 09.11.2026, второе письмо): постройки и двуручник
## закрыты до изучения; покупка списывает цену, отмена возвращает её
func _check_castle_tech() -> void:
	print("\n═════ H. УЛУЧШЕНИЯ ЗАМКА ═════")
	var P: int = Constants.FACTION_PLAYER
	var keys: Array = _UStats.CASTLE_TECHS
	var dressed: int = 0
	for k in keys:
		var d: Variant = _UStats.ECO_UPGRADES.get(k)
		if d != null and String((d as Dictionary).get("icon", "")) != "" \
				and String((d as Dictionary).get("desc", "")) != "":
			dressed += 1
	verdict("H1 три улучшения замка в конфиге, у каждого иконка и описание",
		keys.size() == 3 and dressed == 3, "оформлено %d" % dressed)
	for k in keys:
		GameManager.eco_set_level(P, k, 0)
	verdict("H2 без улучшений: конюшня и мастерская закрыты",
		not GameManager.build_unlocked(P, "stable") and not GameManager.build_unlocked(P, "siege_workshop"))
	verdict("H3 без улучшения двуручник закрыт, подсказка про замок",
		GameManager.unit_locked(P, "swordsman")
		and GameManager.build_unlock_hint("stable").find("замка") >= 0)
	var bar: Building = load("res://scripts/Barracks.gd").new()
	bar.faction = P
	main.world_add(bar)
	bar.global_position = Vector3(-1060.0, 0.0, -980.0)
	await frames(2)
	verdict("H4 бараки не берут заказ двуручников до улучшения",
		not bar.train_from_config("swordsman"))
	verdict("H5 ИИ двуручников нанимать вправе (замок только у игрока)",
		not GameManager.unit_locked(Constants.FACTION_ENEMY, "swordsman")
		and GameManager.build_unlocked(Constants.FACTION_ENEMY, "stable"))
	# Покупка и отмена — общая машина eco_*
	for t in range(4):
		ResourceManager.add_resource(P, t, 100000.0)
	var g0: float = ResourceManager.get_amount(P, 1)
	var bought: bool = GameManager.eco_buy(P, "keep_stable")
	var busy: bool = GameManager.eco_busy(P, "keep_stable")
	var g1: float = ResourceManager.get_amount(P, 1)
	var cancelled: bool = GameManager.eco_cancel(P, "keep_stable")
	var g2: float = ResourceManager.get_amount(P, 1)
	verdict("H6 покупка списала цену и пошла таймером, отмена вернула",
		bought and busy and g1 < g0 and is_equal_approx(g2, g0),
		"%.0f → %.0f → %.0f" % [g0, g1, g2])
	for k in keys:
		GameManager.eco_set_level(P, k, 1)
	verdict("H7 после улучшений: подсказка «замка» снята, двуручник открыт",
		GameManager.build_unlock_hint("stable").find("замка") < 0
		and GameManager.build_unlock_hint("siege_workshop").find("замка") < 0
		and not GameManager.unit_locked(P, "swordsman"))
	var ok: bool = bar.train_from_config("swordsman")
	verdict("H8 бараки берут заказ двуручников после улучшения", ok)
	if ok:
		bar.cancel_order("swordsman")
	verdict("H9 у новых зданий своя колонка темпа найма",
		"stable" in _UStats.TRAIN_UPG_BUILDINGS and "siege_workshop" in _UStats.TRAIN_UPG_BUILDINGS
		and _UStats.ECO_UPGRADES.has("train_horseman") and _UStats.ECO_UPGRADES.has("train_catapult")
		and _UStats.ECO_UPGRADES.has("train_swordsman"))
	bar.queue_free()

## I. Катапульта: обзор пехотинца, лента перезарядки после броска
func _check_catapult_extras() -> void:
	print("\n═════ I. КАТАПУЛЬТА: ОБЗОР И ПЕРЕЗАРЯДКА ═════")
	var p0 := Vector3(-900.0, 0.0, -1100.0)
	var foes := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0, 6, 3, 0.8)
	_freeze(foes, 50.0)
	var c := _spawn(CATA, Constants.FACTION_PLAYER, p0 + Vector3(0.0, 0.0, -22.0))
	var sp := _spawn(SPEAR, Constants.FACTION_PLAYER, p0 + Vector3(6.0, 0.0, -40.0))
	await pframes(4)
	verdict("I1 обзор катапульты = обзор копейщика и меньше её дальности",
		is_equal_approx(c.vision_range(), sp.vision_range()) and c.vision_range() < c.attack_range,
		"обзор %.1f, копейщик %.1f, дальность %.1f" % [c.vision_range(), sp.vision_range(), c.attack_range])
	c.command_attack(foes[1], true, false, true)
	var lim: int = int((c._effective_cooldown() + 6.0) * 60.0)
	for _k in range(lim):
		await get_tree().physics_frame
		if int(c.get("reloads_shown")) > 0:
			break
	verdict("I2 после броска — лента зарядки", int(c.get("reloads_shown")) > 0,
		"бросков %d, зарядок %d" % [int(c.get("shots_fired")), int(c.get("reloads_shown"))])
	_kill_all(foes)
	_kill_all([c, sp])
	await _no_stones()

## J. Натиск всадника: рывок начинается в ~charge_range (14 м) от цели, и
## скорость на рывке заметно выше хода
func _check_charge_14() -> void:
	print("\n═════ J. НАТИСК ВСАДНИКА С 14 М ═════")
	var p0 := Vector3(-850.0, 0.0, -1100.0)
	var foes := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0, 6, 3, 0.8)
	_freeze(foes, 50.0)
	var h := _spawn(HORSE, Constants.FACTION_PLAYER, p0 + Vector3(0.0, 0.0, -40.0))
	await pframes(4)
	h.command_attack(foes[1], true, true, true)
	var d_start: float = -1.0
	var v_walk: float = 0.0
	var v_charge: float = 0.0
	var prev: Vector3 = h.global_position
	for _k in range(60 * 15):
		await get_tree().physics_frame
		if not is_instance_valid(h) or h.is_dead():
			break
		var cur: Vector3 = h.global_position
		var v: float = Vector2(cur.x - prev.x, cur.z - prev.z).length() * 60.0
		prev = cur
		var d: float = Vector2(cur.x - p0.x, cur.z - p0.z).length()
		if h.is_charging:
			if d_start < 0.0:
				d_start = d
			v_charge = maxf(v_charge, v)
		elif d_start < 0.0 and d < 30.0:
			v_walk = maxf(v_walk, v)
		if _damaged(foes) > 0:
			break
	var want: float = h.charge_range
	verdict("J1 рывок начат около charge_range от цели",
		d_start > 0.0 and absf(d_start - want) < 3.5,
		"начат на %.1f м, charge_range %.1f" % [d_start, want])
	verdict("J2 скорость на рывке выше хода в 1.6+ раза",
		v_walk > 0.1 and v_charge > v_walk * 1.6,
		"ход %.1f м/с, рывок %.1f м/с" % [v_walk, v_charge])
	verdict("J3 рывок отмечен (лента, пыль, звук)", int(h.get("charges_started")) > 0)
	verdict("J4 удар дошёл", _damaged(foes) > 0)
	_kill_all(foes)
	_kill_all([h])

# ═════════════════════════════════════════════════════════════════════════════
# L. ЧИСЛЕННОСТЬ 30 И ШИРОКИЙ ФРОНТ (ТЗ 11.11.2026)
# ═════════════════════════════════════════════════════════════════════════════
## Всадники и двуручники — отряд 30 (конфиг и найм согласованы), интервал
## строя по роду шире пехотного (Unit.formation_spacing_mult) и в разметке по
## умолчанию, и в протяжке приказа; три катапульты — на дистанции друг от
## друга; пехота — как была
func _min_pair(pts: Array) -> float:
	var best: float = INF
	for i in range(pts.size()):
		for j in range(i + 1, pts.size()):
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[j]
			best = minf(best, Vector2(a.x - b.x, a.z - b.z).length())
	return best

func _check_wide_front() -> void:
	print("\n═════ L. ЧИСЛЕННОСТЬ 30 И ШИРОКИЙ ФРОНТ ═════")
	var sz_h: int = _UStats.squad_size("horseman")
	var sz_s: int = _UStats.squad_size("swordsman")
	verdict("L1 всадники — отряд 30", sz_h == 30, "%d" % sz_h)
	verdict("L2 двуручники — отряд 30", sz_s == 30, "%d" % sz_s)
	verdict("L3 найм согласован с конфигом (конюшня, бараки)",
		int(_UStats.train_cfg("stable", "horseman").get("squad", 0)) == sz_h
		and int(_UStats.train_cfg("barracks", "swordsman").get("squad", 0)) == sz_s)
	var k_h: float = _UStats.formation_spacing_mult("horseman")
	var k_s: float = _UStats.formation_spacing_mult("swordsman")
	var k_c: float = _UStats.formation_spacing_mult("catapult")
	verdict("L4 множители фронта: всадник и двуручник > 1, катапульта ≥ 3, пехота 1",
		k_h > 1.0 and k_s > 1.0 and k_c >= 3.0 and _UStats.formation_spacing_mult("spearman") == 1.0,
		"всадник %.1f двуручник %.1f катапульта %.1f" % [k_h, k_s, k_c])
	var sm = main.selection_manager
	var p0 := Vector3(-900.0, 0.0, -1000.0)
	# Разметка по умолчанию (GameManager._default_block_slots) — всадники
	var horse: Array = _squad(HORSE, Constants.FACTION_PLAYER, "horseman", p0, sz_h, 10, 0.7)
	await pframes(2)
	var sid_h: int = (horse[0] as Unit).squad_id
	var def_h: Array = GameManager._default_block_slots(sid_h, horse)
	var spear: Array = _squad(SPEAR, Constants.FACTION_PLAYER, "spearman", p0 + Vector3(0.0, 0.0, 40.0), 20, 5, 0.6)
	await pframes(2)
	var def_s: Array = GameManager._default_block_slots((spear[0] as Unit).squad_id, spear)
	var mp_h: float = _min_pair(def_h)
	var mp_s: float = _min_pair(def_s)
	verdict("L5 разметка по умолчанию: всадники в %.1f раза шире копейщиков" % k_h,
		def_h.size() == sz_h and mp_h >= mp_s * k_h * 0.95,
		"всадники %.2f м, копейщики %.2f м" % [mp_h, mp_s])
	# Протяжка приказа (SelectionManager): интервал в шеренге × множитель
	var a := p0 + Vector3(-12.0, 0.0, 20.0)
	var b := p0 + Vector3(12.0, 0.0, 20.0)
	var plan_h: Dictionary = sm._mono_formation_slots(a, b, horse)
	var plan_s: Dictionary = sm._mono_formation_slots(a, b, spear)
	var fp_h: float = _min_pair(plan_h["slots"])
	var fp_s: float = _min_pair(plan_s["slots"])
	verdict("L6 протяжка: всадники шире копейщиков в %.1f раза" % k_h,
		(plan_h["slots"] as Array).size() == sz_h and fp_h >= fp_s * k_h * 0.95,
		"всадники %.2f м, копейщики %.2f м" % [fp_h, fp_s])
	verdict("L7 копейщики в протяжке — прежний интервал (≈ UNIT_SPACING)",
		absf(fp_s - sm.UNIT_SPACING) < 0.05, "%.2f м" % fp_s)
	# Три катапульты — на дистанции
	var cats: Array = _squad(CATA, Constants.FACTION_PLAYER, "catapult", p0 + Vector3(40.0, 0.0, 0.0), 3, 3, 3.0)
	await pframes(2)
	var def_c: Array = GameManager._default_block_slots((cats[0] as Unit).squad_id, cats)
	var plan_c: Dictionary = sm._mono_formation_slots(a + Vector3(40.0, 0.0, 0.0), b + Vector3(40.0, 0.0, 0.0), cats)
	var dc: float = _min_pair(def_c)
	var fc: float = _min_pair(plan_c["slots"])
	verdict("L8 катапульты стоят раздельно (≥ 3 м и по умолчанию, и в протяжке)",
		def_c.size() == 3 and (plan_c["slots"] as Array).size() == 3 and dc >= 3.0 and fc >= 3.0,
		"по умолчанию %.1f м, протяжка %.1f м" % [dc, fc])
	# Габарит места отряда растёт вместе с фронтом (free_squad_spot)
	var r_h: float = GameManager.squad_spot_radius(sid_h)
	var r_s: float = GameManager.squad_spot_radius((spear[0] as Unit).squad_id)
	verdict("L9 габарит места всадников шире, чем у копейщиков",
		r_h > r_s * 1.3, "всадники %.1f м (30), копейщики %.1f м (20)" % [r_h, r_s])
	_kill_all(horse)
	_kill_all(spear)
	_kill_all(cats)
	await pframes(2)

# ═════════════════════════════════════════════════════════════════════════════
# M. КАТАПУЛЬТА: ДОВОРОТ КОРПУСА ПЕРЕД БРОСКОМ (ТЗ 11.11.2026)
# ═════════════════════════════════════════════════════════════════════════════
## Орудие с одним ракурсом поворачивается в плоскости билборда (базис слота
## общей отрисовки); бросок — только лицом к цели: корпус, развёрнутый от
## цели, сперва доворачивается, и лишь потом идёт лента и ядро
# ═════════════════════════════════════════════════════════════════════════════
# N. КАТАПУЛЬТА: ТОЛЬКО ВЛЕВО / ВПРАВО, РАСКОЛ И КАМЕНЬ В ЗЕМЛЕ (ТЗ 11.11.2026)
# ═════════════════════════════════════════════════════════════════════════════
func _check_catapult_flip() -> void:
	print("\n═════ N. КАТАПУЛЬТА: ЗЕРКАЛО ВМЕСТО ПОВОРОТА, РАСКОЛ ЯДРА ═════")
	var p0 := Vector3(-900.0, 0.0, -820.0)
	var cam = main.get("_camera")
	if cam != null:
		cam.set_process(false)
		cam.jump_to(p0, cam.get("min_height"))
	GameManager.update_view_point(p0, 80.0)
	await pframes(4)
	await _no_stones()
	var right: Vector3 = GameManager.camera_right()
	right.y = 0.0
	right = right.normalized()
	var imp0: int = _Stone.impacts_shown
	var stk0: int = _Stone.stuck_total
	var ok_side := true
	var ok_turn := true
	var shots := 0
	for sgn in [1.0, -1.0]:
		var foes := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0 + right * (22.0 * sgn), 9, 3, 0.8)
		_freeze(foes, 20.0)
		var c := _spawn(CATA, Constants.FACTION_PLAYER, p0)
		await pframes(6)
		var sf0: int = int(c.get("shots_fired"))
		c.command_attack(foes[4], true, false, true)
		for _k in range(60 * 30):
			await get_tree().physics_frame
			if int(c.get("shots_fired")) > sf0:
				break
		if int(c.get("shots_fired")) > sf0:
			shots += 1
		# Разворот 16.11.2026 («едут задом наперёд»): передок рамы на листе справа,
		# зеркало — когда цель слева по экрану
		if bool(c._flip_h_state) != (sgn < 0.0):
			ok_side = false
		if not is_nan(c.turn_angle()):
			ok_turn = false
		var army = GameManager.army
		var bb: int = army.row_rb_b(c._soa) if c._soa >= 0 else -1
		if bb >= 0:
			var sl: PackedFloat32Array = army.rb_slot(bb, army.row_rb_i(c._soa))
			if sl.size() >= 12 and absf(atan2(sl[8], sl[0])) > 0.02:
				ok_turn = false
		await _no_stones()
		_kill_all(foes)
		_kill_all([c])
		await pframes(4)
	verdict("N1 бросок состоялся в обе стороны без доворота", shots == 2, "бросков %d из 2" % shots)
	verdict("N2 цель слева — зеркало, цель справа — без зеркала", ok_side)
	verdict("N3 угла поворота нет ни у бойца, ни в базисе слота", ok_turn)
	verdict("N4 при падении ядра показан раскол", _Stone.impacts_shown - imp0 >= 2,
		"расколов %d" % (_Stone.impacts_shown - imp0))
	var debris := 0
	for n in get_tree().get_nodes_in_group("catapult_debris"):
		if is_instance_valid(n) and not (n as Node).is_queued_for_deletion():
			debris += 1
	verdict("N5 камень остался торчать из земли", _Stone.stuck_total - stk0 >= 2 and debris >= 2,
		"оставлено %d, узлов на поле %d" % [_Stone.stuck_total - stk0, debris])

func _check_catapult_turn() -> void:
	print("\n═════ M. КАТАПУЛЬТА: СПЕРВА ЛИЦОМ К ЦЕЛИ ═════")
	var p0 := Vector3(-900.0, 0.0, -900.0)
	# Орудие обязано быть «в кадре» — визуальный тик ведёт доворот
	var cam = main.get("_camera")
	if cam != null:
		cam.set_process(false)
		cam.jump_to(p0, cam.get("min_height"))
	# Площадка стенда лежит ЗА кромкой карты: фокус камеры зажат границами и
	# до неё не доезжает, а точку обзора докладывает её же _process, который
	# заморожен. Докладываем сами — иначе seen = false, и поза (а с ней
	# доворот корпуса) не считается вовсе
	GameManager.update_view_point(p0, 80.0)
	await pframes(4)
	verdict("M1 оси камеры известны", GameManager.camera_axes_valid())
	var foes := _squad(SPEAR, Constants.FACTION_ENEMY, "spearman", p0 + Vector3(22.0, 0.0, 0.0), 9, 3, 0.8)
	_freeze(foes, 20.0)
	var c := _spawn(CATA, Constants.FACTION_PLAYER, p0)
	await pframes(6)
	await frames(3)
	await _no_stones()
	var tol: float = deg_to_rad(float(c.get("TURN_TOL_DEG")))
	var to_t: Vector3 = (foes[4] as Node3D).global_position - c.global_position
	to_t.y = 0.0
	var a_t: float = c.screen_angle(to_t)
	var w0: int = int(c.get("turns_waited"))
	var sf0: int = int(c.get("shots_fired"))
	c.command_attack(foes[4], true, false, true)
	# Корпус развёрнут ОТ цели в тот же кадр: доворот не успеет до первого удара
	c._turn_cur = wrapf(a_t + PI, -PI, PI)
	c._turn_goal = c._turn_cur
	var fired := false
	var left_at_shot: float = -1.0
	for _k in range(60 * 30):
		await get_tree().physics_frame
		if int(c.get("shots_fired")) > sf0:
			left_at_shot = c.turn_left()
			fired = true
			break
	verdict("M2 бросок состоялся", fired, "бросков %d" % int(c.get("shots_fired")))
	verdict("M3 перед броском орудие ждало доворота", int(c.get("turns_waited")) > w0,
		"ожиданий %d" % (int(c.get("turns_waited")) - w0))
	verdict("M4 в момент броска корпус смотрит на цель", fired and left_at_shot <= tol + 0.01,
		"остаток %.1f°" % rad_to_deg(maxf(left_at_shot, 0.0)))
	var da: float = absf(wrapf(c.turn_angle() - a_t, -PI, PI))
	verdict("M5 угол корпуса — направление на цель", da < 0.2, "расхождение %.1f°" % rad_to_deg(da))
	# Поворот лежит в базисе слота общей отрисовки (столбец X = (cos, 0, sin))
	var army = GameManager.army
	var bb: int = army.row_rb_b(c._soa) if c._soa >= 0 else -1
	var basis_ok := false
	var rot_got: float = 0.0
	if bb >= 0:
		var sl: PackedFloat32Array = army.rb_slot(bb, army.row_rb_i(c._soa))
		if sl.size() >= 12:
			rot_got = atan2(sl[8], sl[0])
			var expect: float = wrapf(c.turn_angle() - deg_to_rad(float(c.get("FIRE_DIR_DEG"))), -PI, PI)
			basis_ok = absf(wrapf(rot_got - expect, -PI, PI)) < 0.05
	verdict("M6 поворот записан в базис слота", basis_ok,
		"в буфере %.1f°, привязка %s" % [rad_to_deg(rot_got), "есть" if bb >= 0 else "нет"])
	# На марше корпус смотрит по ходу
	_kill_all(foes)
	await pframes(2)
	c.command_move(p0 + Vector3(-30.0, 0.0, 0.0), false, Vector3.ZERO, false, true)
	for _k in range(60 * 5):
		await get_tree().physics_frame
	var a_w: float = c.screen_angle(Vector3(-1.0, 0.0, 0.0))
	var dw: float = absf(wrapf(c.turn_angle() - a_w, -PI, PI))
	verdict("M7 на марше корпус смотрит по ходу", dw < 0.35, "расхождение %.1f°" % rad_to_deg(dw))
	_kill_all([c])
	await pframes(2)
