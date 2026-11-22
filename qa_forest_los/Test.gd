extends Node

## ═══════════════════════════════════════════════════════════════════════════
## СТЕНД: ИНИЦИАТИВА НЕ ВИДИТ СКВОЗЬ ГЛУХОЙ ЛЕС (ТЗ 03.11.2026, письмо 4, п. 5)
## ═══════════════════════════════════════════════════════════════════════════
##   A  предикат ядра: стена 4 м режет линию, одиночный ствол — нет;
##   B  отряд в «Вольно» с врагом за лесом-стеной в 8 м цель не берёт;
##   C  контроль: ручка aggro_forest_los выключена — тот же отряд цель берёт;
##   D  враг сбоку без леса — берёт и с ручкой.
## Запуск: godot --headless --path . res://qa_forest_los/Test.tscn

const _Opt := preload("res://scripts/perf_config.gd")

var main = null
var _pass: int = 0
var _fail: int = 0
var _done: bool = false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(240.0).timeout.connect(func():
		if not _done:
			print("  СТОРОЖ: стенд не завершился за 240 с")
			_finish())

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func game_wait(sec: float) -> void:
	var t0: float = Unit.game_sec
	var cap: int = int(sec * 120.0) + 60
	while Unit.game_sec - t0 < sec and cap > 0:
		await get_tree().physics_frame
		cap -= 1

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО",
		("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	_Opt.aggro_forest_los = true
	print("\n═════ ИТОГ qa_forest_los: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)

func _mk(fac: int, kind: String, scene: String, at: Vector3, n: int) -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in range(n):
		var u: Unit = load(scene).instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i % 4) * 0.8 - 1.2, 0.0, float(i / 4) * 0.8)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

func _members(sid: int) -> Array:
	var out: Array = []
	if not GameManager.squads.has(sid):
		return out
	for m in (GameManager.squads[sid]["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			out.append(m)
	return out

func _wipe(sid: int) -> void:
	for u in _members(sid):
		(u as Unit).set_tick(false)
		(u as Unit).take_damage(99999.0, null)

func _engaged(sid: int) -> int:
	var n := 0
	for u in _members(sid):
		var t = (u as Unit).attack_target
		if t != null and is_instance_valid(t):
			n += 1
	return n

## Ровная пустая площадка в поле: без воды, леса и построек в 20 м
func _flat_spot() -> Vector3:
	var x: float = -60.0
	while x < 60.0:
		var z: float = -60.0
		while z < 60.0:
			var ok := true
			var dx: float = -20.0
			while dx <= 20.0 and ok:
				var dz: float = -20.0
				while dz <= 20.0 and ok:
					if not GameManager.is_passable(x + dx, z + dz) \
							or GameManager.army.forest_at(x + dx, z + dz):
						ok = false
					dz += 4.0
				dx += 4.0
			if ok:
				return Vector3(x, GameManager.get_terrain_height(x, z), z)
			z += 10.0
		x += 10.0
	return Vector3.INF

## Сценарий: наш отряд в «Вольно», враг за стеной (wall) или сбоку
## Враг за стеной: ближе радиуса поиска «Вольно» (EASE_SEEK_RADIUS 12 → 6 м,
## разворот 11.11.2026), но за лесом (z+2.5…6.5)
const FOE_Z := 6.6
## Ближайшая пара «наш — чужой» последнего сценария, м
var _near: float = INF
func _scene(c: Vector3, wall: bool) -> int:
	var ours := _mk(Constants.FACTION_PLAYER, "spearman", "res://scenes/units/Spearman.tscn", c, 8)
	for u in _members(ours):
		(u as Unit).stance = "attack"
	var foe_at: Vector3 = c + (Vector3(0, 0, FOE_Z) if wall else Vector3(7.0, 0, 0))
	var foes := _mk(Constants.FACTION_ENEMY, "spearman", "res://scenes/units/Spearman.tscn", foe_at, 4)
	for u in _members(foes):
		(u as Unit).set_tick(false)
	_near = INF
	for u in _members(ours):
		for v in _members(foes):
			_near = minf(_near, (u as Unit).global_position.distance_to((v as Unit).global_position))
	await game_wait(3.0)
	var eng: int = _engaged(ours)
	_wipe(ours)
	_wipe(foes)
	await pframes(10)
	return eng

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(3)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	main.set_process(false)
	for u in GameManager._live_units:
		if u != null and is_instance_valid(u):
			(u as Unit).set_tick(false)
	await pframes(4)
	var c: Vector3 = _flat_spot()
	if not c.is_finite():
		verdict("A0 ровная площадка", false)
		_finish()
		return
	# Чужие в 60 м от площадки — вон (дикие и стартовые вмешиваются в агро)
	for u in GameManager._live_units.duplicate():
		if u == null or not is_instance_valid(u) or (u as Unit).is_dead():
			continue
		var up: Vector3 = (u as Unit).global_position
		if Vector2(up.x - c.x, up.z - c.z).length() < 60.0:
			(u as Unit).take_damage(99999.0, null)
	await pframes(6)
	var army = GameManager.army
	# Стена леса поперёк Z: полоса 12 × 4 м между отрядом и врагом
	var wz: float = c.z + 3.5
	var x: float = c.x - 6.0
	while x <= c.x + 6.0:
		army.forest_add(x, wz, 1.2)
		army.forest_add(x, wz + 2.0, 1.2)
		x += 1.0
	# Одиночный ствол сбоку
	army.forest_add(c.x + 3.5, c.z, 0.6)

	print("\n═════ A. ПРЕДИКАТ ═════")
	var run: float = _Opt.aggro_forest_run
	verdict("A1 стена режет линию", army.forest_line_blocked(c.x, c.z, c.x, c.z + FOE_Z, run))
	verdict("A2 одиночный ствол не режет", not army.forest_line_blocked(c.x, c.z, c.x + 7.0, c.z, run))
	verdict("A3 чистая линия свободна", not army.forest_line_blocked(c.x, c.z, c.x - 7.0, c.z, run))

	print("\n═════ B-D. ОТРЯД ═════")
	_Opt.aggro_forest_los = true
	var b: int = await _scene(c, true)
	verdict("B1 за глухим лесом цель не взял", b == 0, "с целью %d из 8" % b)
	_Opt.aggro_forest_los = false
	var cc: int = await _scene(c, true)
	verdict("C0 цель контроля в радиусе поиска «Вольно»", _near < maxf(Unit.AGGRO_RADIUS, Unit.EASE_SEEK_RADIUS), "%.2f м" % _near)
	verdict("C1 контроль без ручки: цель взял", cc > 0, "с целью %d из 8" % cc)
	_Opt.aggro_forest_los = true
	var d: int = await _scene(c, false)
	verdict("D1 враг сбоку без леса — взял", d > 0, "с целью %d из 8" % d)
	_finish()
