extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ТЫЛ ИДЁТ В АТАКУ СКВОЗЬ СВОИ РЯДЫ (ТЗ 15.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Впереди стоит свой отряд копейщиков, за ним — мечники (или род rear=).
## Мечникам — приказ атаки игрока на чужой отряд по ту сторону своих.
##   A. Передний отряд СТОИТ в «Защите» (покой): тыл обязан пройти сквозь его
##      ряды и вступить в бой; передний отряд остаётся на месте.
##   B. Передний отряд РУБИТСЯ с тем же врагом: тыл не продавливает клинч —
##      дерущиеся ряды вперёд не выталкиваются; тыл выходит к врагу с флангов.
## Запуск: godot --headless --path . res://qa_ally_pass/Test.tscn
##   -- rear=warrior|swordsman|horseman  (A/B: knob=ally_pass:0)

const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _log: Array = []
var _args: Dictionary = {}
var _mine: Dictionary = {}
const F := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = String(a).split("=")
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	call_deferred("_run")
	var t := get_tree().create_timer(400.0)
	t.timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
		_fail += 1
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

func _finish() -> void:
	print("\n═════ ИТОГ qa_ally_pass: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func _spawn(kind: String, fac: int, at: Vector3) -> Unit:
	var scene: PackedScene = Building.PRELOAD_SCENES.get(kind)
	var u: Unit = scene.instantiate()
	u.faction = fac
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	return u

## Отряд: фронт к +X, ряды уходят назад (−X)
func _squad(kind: String, fac: int, at: Vector3, n: int, cols: int, gap: float) -> Array:
	var sid: int = GameManager.new_squad(fac, kind)
	var men: Array = []
	for i in range(n):
		var p := at + Vector3(-float(i / cols) * gap, 0.0, (float(i % cols) - float(cols - 1) * 0.5) * gap)
		var u := _spawn(kind, fac, p)
		u.post_pos = u.global_position
		GameManager.add_to_squad(sid, u)
		_mine[u.get_instance_id()] = true
		men.append(u)
	return [sid, men]

## wide=1: фронт своих — три отряда в ряд (флангов у тыла нет)
func _wide(fr: Array, site: Vector3) -> void:
	if String(_args.get("wide", "0")) != "1":
		return
	for dz in [-11.5, 11.5]:
		fr[1].append_array(_squad("spearman", F, site + Vector3(0, 0, dz), 60, 15, 0.75)[1])

func _alive(men: Array) -> Array:
	var out: Array = []
	for u in men:
		if u != null and is_instance_valid(u) and not (u as Unit).is_dead():
			out.append(u)
	return out

func _purge() -> void:
	for n in get_tree().get_nodes_in_group("all_units"):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or _mine.has(u.get_instance_id()):
			continue
		u.take_damage(1e12)

func _free(men: Array) -> void:
	for u in _alive(men):
		_mine.erase((u as Unit).get_instance_id())
		(u as Unit).take_damage(1e12)

func _median(a: Array) -> float:
	if a.is_empty():
		return 0.0
	a.sort()
	return float(a[a.size() / 2])

## Приказ атаки игрока (ПКМ по врагу): замок, цель — по моделям отряда
func _order_attack(men: Array, foes: Array) -> void:
	var fl: Array = _alive(foes)
	if fl.is_empty():
		return
	for m in _alive(men):
		(m as Unit).command_attack(fl[0], true, true, true)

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
	_Opt.truce_strict = false
	# Подход строем ведёт ХОДОМ (сквозь своих он проходит и так) — стенд
	# судит именно приказ атаки
	_Opt.player_form_approach = false
	var rear: String = String(_args.get("rear", "warrior"))
	await _case_a(Vector3(120.0, 0.0, 60.0), rear)
	await _case_b(Vector3(120.0, 0.0, -40.0), rear)
	_finish()

## ── A. Передний отряд стоит в «Защите» ──────────────────────────────────────
func _case_a(site: Vector3, rear: String) -> void:
	print("\n═════ A. ТЫЛ (%s) СКВОЗЬ СТОЯЩИЙ В «ЗАЩИТЕ» СВОЙ ОТРЯД ═════" % rear)
	main._clear_area_of_resources(site, 70.0)
	_purge()
	await pframes(3)
	var fr: Array = _squad("spearman", F, site, 60, 15, 0.75)        # 4 ряда, фронт 10.5 м
	_wide(fr, site)
	var rr: Array = _squad(rear, F, site + Vector3(-7.0, 0, 0), 30, 10, 0.8)
	var en: Array = _squad("goblin_spearman", Constants.FACTION_GOBLIN, site + Vector3(13.0, 0, 0), 40, 10, 1.2)
	for u in fr[1]:
		(u as Unit).set_stance("defense")
	GameManager.on_squad_stance(int(fr[0]), "defense")
	# Враг стоит на месте (заморожен — но цель и тело): замер прохода, а не боя
	for u in en[1]:
		(u as Unit).set_tick(false)
	await pframes(40)
	var p0: Dictionary = {}
	for u in fr[1]:
		p0[u] = (u as Unit).global_position
	var front_x: float = site.x
	_order_attack(rr[1], en[1])
	var t := 0
	var t_half := -1
	var held_max := 0
	var disp_max := 0.0
	while t < 60 * 25:
		await pframes(15)
		t += 15
		var live: Array = _alive(rr[1])
		var through := 0
		var held := 0
		for m in live:
			var u := m as Unit
			if u.global_position.x > front_x + 0.8:
				through += 1
			elif u.state == Unit.State.ATTACKING and not u.moved_recently():
				held += 1
		held_max = maxi(held_max, held)
		var ds: Array = []
		for u2 in _alive(fr[1]):
			ds.append((u2 as Unit).global_position.distance_to(p0[u2]))
		disp_max = maxf(disp_max, _median(ds))
		if t % 120 == 0:
			print("  t=%4.1f с: тыл за фронтом своих %d из %d, стоят в упоре %d; сдвиг переднего отряда (медиана) %.2f м" % [
				float(t) / 60.0, through, live.size(), held, _median(ds)])
		if t_half < 0 and through * 10 >= live.size() * 6:
			t_half = t
		if t_half >= 0 and t - t_half >= 240:
			break
	verdict("A1 ≥ 60 %% тыла прошло за фронт своих за 12 с", t_half >= 0 and t_half <= 60 * 12,
		("за %.1f с" % (float(t_half) / 60.0)) if t_half >= 0 else "не прошло за 25 с, в упоре до %d" % held_max)
	# Передний отряд на месте: после прохода (4 с) медиана сдвига мала
	await pframes(120)
	var ds2: Array = []
	var idle := 0
	for u3 in _alive(fr[1]):
		ds2.append((u3 as Unit).global_position.distance_to(p0[u3]))
		if (u3 as Unit).stance == "defense":
			idle += 1
	verdict("A2 передний отряд остался на месте (медиана сдвига ≤ 0.6 м, в пике ≤ 1.2 м)",
		_median(ds2) <= 0.6 and disp_max <= 1.2, "итог %.2f м, пик %.2f м" % [_median(ds2), disp_max])
	verdict("A3 «Защита» переднего отряда не снята", idle == _alive(fr[1]).size(), "%d из %d" % [idle, _alive(fr[1]).size()])
	var eng := 0
	for m2 in _alive(rr[1]):
		if not (m2 as Unit)._target_out_of_reach():
			eng += 1
	verdict("A4 тыл достаёт врага (≥ 30 %% на длине оружия)", eng * 10 >= _alive(rr[1]).size() * 3,
		"%d из %d" % [eng, _alive(rr[1]).size()])
	_free(fr[1]); _free(rr[1]); _free(en[1])
	await pframes(10)

## ── B. Передний отряд рубится ───────────────────────────────────────────────
func _case_b(site: Vector3, rear: String) -> void:
	print("\n═════ B. ТЫЛ (%s) ЗА ДЕРУЩИМСЯ СВОИМ ОТРЯДОМ ═════" % rear)
	main._clear_area_of_resources(site, 70.0)
	_purge()
	await pframes(3)
	# ── СНОС МАССОЙ НА ВРЕМЯ БЛОКА СНЯТ (18.11.2026) ────────────────────────
	# B1 стережёт «тыл не продавливает СВОЮ дерущуюся линию». Но линию двигает
	# и заказанный 11.11 снос фронта массой (mass_drift): подошедший тыл
	# поднимает перевес выше 1.3, и клинч законно едет на врага до 0.45 м/с.
	# Бисекция: mass_drift:0 — пик 1.04 м (зелёный), ally_pass:0 — 2.91 м
	# (красный, то есть проход тыла тут ни при чём). Две механики разведены:
	# снос снят, как qa_combat_gate E снимает коробку
	var drift_was: bool = _Opt.mass_drift
	_Opt.mass_drift = false
	var fr: Array = _squad("spearman", F, site, 60, 15, 0.75)
	_wide(fr, site)
	var rr: Array = _squad(rear, F, site + Vector3(-9.0, 0, 0), 30, 10, 0.8)
	var en: Array = _squad("goblin_spearman", Constants.FACTION_GOBLIN, site + Vector3(9.0, 0, 0), 80, 16, 1.0)
	if String(_args.get("wide", "0")) == "1":
		for dz in [-16.0, 16.0]:
			en[1].append_array(_squad("goblin_spearman", Constants.FACTION_GOBLIN, site + Vector3(9.0, 0, dz), 80, 16, 1.0)[1])
	# Бой держится на время замера: запас обеим линиям ×6
	for u in fr[1] + en[1]:
		(u as Unit).max_health *= 6.0
		(u as Unit).current_health = (u as Unit).max_health
	for u in en[1]:
		(u as Unit).command_attack(fr[1][randi() % fr[1].size()], true)
	for u in fr[1]:
		(u as Unit).command_attack(en[1][randi() % en[1].size()], true)
	# Клинч завязался
	var t := 0
	while t < 900:
		await pframes(15)
		t += 15
		var busy := 0
		for m in _alive(fr[1]):
			if not (m as Unit)._target_out_of_reach():
				busy += 1
		if busy * 4 >= _alive(fr[1]).size():
			break
	await pframes(60)
	# Линия клинча: медиана X переднего ряда своих
	var fx: Array = []
	for u2 in _alive(fr[1]):
		fx.append((u2 as Unit).global_position.x)
	fx.sort()
	var line0: float = float(fx[int(fx.size() * 0.75)])
	_order_attack(rr[1], en[1])
	var line_push := 0.0
	var eng_best := 0
	t = 0
	while t < 60 * 20:
		await pframes(15)
		t += 15
		var fx2: Array = []
		for u3 in _alive(fr[1]):
			fx2.append((u3 as Unit).global_position.x)
		if fx2.size() < 8:
			break
		fx2.sort()
		line_push = maxf(line_push, float(fx2[int(fx2.size() * 0.75)]) - line0)
		var eng := 0
		var inside := 0
		for m2 in _alive(rr[1]):
			var u4 := m2 as Unit
			if not u4._target_out_of_reach():
				eng += 1
			if absf(u4.global_position.z - site.z) < 5.0 and u4.global_position.x > float(fx2[int(fx2.size() * 0.25)]):
				inside += 1
		eng_best = maxi(eng_best, eng)
		if t % 120 == 0:
			print("  t=%4.1f с: тыл достаёт врага %d из %d, внутри рядов своих %d; линия клинча ушла на %.2f м" % [
				float(t) / 60.0, eng, _alive(rr[1]).size(), inside, float(fx2[int(fx2.size() * 0.75)]) - line0])
	verdict("B1 клинч не продавлен тылом (линия своих ушла вперёд ≤ 1.5 м)", line_push <= 1.5, "пик %.2f м" % line_push)
	verdict("B2 тыл вышел к врагу (в пике ≥ 20 %% на длине оружия)", eng_best * 5 >= _alive(rr[1]).size(),
		"пик %d из %d" % [eng_best, _alive(rr[1]).size()])
	_Opt.mass_drift = drift_was
	_free(fr[1]); _free(rr[1]); _free(en[1])
	await pframes(10)
