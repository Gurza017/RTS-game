extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 8: КАМНИ КАТАПУЛЬТ НЕ ЛЕЖАТ КУЧЕЙ В БАШНЕ.
## Ядро, легшее в основание постройки, оставляло «камень в земле» под её
## рисунком. Теперь попадание даёт только раскол; часть камней отлетает и
## ложится вокруг основания, легшие за постройкой — мельче.
## Проверяется: 40 ядер в красную башню (разброс как у орудия, 1.6 м) — ни
## одного оставшегося камня внутри кромки основания; камни вокруг есть, все
## за кромкой, не дальше 2.6 м от неё; за башней мельче, чем перед ней; урон
## башня получает как раньше; ядро в чистое поле оставляет камень на месте.
## A/B: knob=stone_hit_clean:0 — камни остаются в основании башни.
## godot --headless --path . res://qa_m19_08_stone_hit/Test.tscn -- nowait=1
const _Stone := preload("res://scripts/units/CatapultStone.gd")

func _init() -> void:
	STAND = "qa_m19_08_stone_hit"

func _shoot(from: Vector3, to: Vector3, tb) -> void:
	var s = _Stone.new()
	s.dmg = 10.0
	s.splash_r = 3.2
	s.bld_mult = 1.0
	s.fac = P
	s.target_bld = tb
	s.launch(from + Vector3(0, 1.8, 0), to, 30.0, 0.3)
	main.world_add(s)

## Оставшиеся камни (не расколы): Sprite3D с обрезкой кадра
func _stones() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("catapult_debris"):
		if is_instance_valid(n) and (n as Sprite3D).region_enabled and not (n as Node).is_queued_for_deletion():
			out.append(n)
	return out

func _cases() -> void:
	var on: bool = _Opt.stone_hit_clean
	print("stone_hit_clean = ", on)
	var at: Vector3 = flat_spot(60.0, 60.0) + Vector3(30, 0, 30)
	var tw: Building = _bld("res://scripts/Tower.gd", E, at)
	await frames(20)
	var hp0: float = tw.current_health
	var c: Vector3 = tw.ring_center()
	var rr: float = tw.ring_radius()
	print("  башня: центр кольца ", c, ", радиус %.2f м, HP %.0f" % [rr, hp0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(40):
		var a: float = rng.randf() * TAU
		var o: float = sqrt(rng.randf()) * 1.6
		_shoot(at + Vector3(0, 0, 25), tw.global_position + Vector3(cos(a) * o, 0, sin(a) * o), tw)
		await frames(3)
	await gsec(3.0)
	var inside := 0
	var around := 0
	var far := 0.0
	var sc_front := 0.0
	var n_front := 0
	var sc_back := 0.0
	var n_back := 0
	var f: Vector3 = GameManager.camera_forward()
	f.y = 0.0
	f = f.normalized()
	for st in _stones():
		var p: Vector3 = (st as Node3D).global_position
		var d: float = Vector2(p.x - c.x, p.z - c.z).length()
		if d < rr + 0.45:
			inside += 1
		else:
			around += 1
			far = maxf(far, d - rr)
			if (p - c).dot(f) > 1.0:
				sc_back += (st as Node3D).scale.x
				n_back += 1
			elif (p - c).dot(f) < -1.0:
				sc_front += (st as Node3D).scale.x
				n_front += 1
	var dmg_done: float = hp0 - tw.current_health
	print("  после 40 ядер: камней в основании %d, вокруг %d (до %.1f м от кромки), перед башней %d (масштаб %.2f), за башней %d (масштаб %.2f), урон %.0f" % [
		inside, around, far, n_front, sc_front / float(maxi(n_front, 1)), n_back, sc_back / float(maxi(n_back, 1)), dmg_done])
	verdict("A0 башня получает урон от всех 40 ядер", absf(dmg_done - 400.0) < 1.0 or tw.current_health <= 0.0, "%.0f" % dmg_done)
	if on:
		verdict("A1 в основании башни камней нет", inside == 0, "%d" % inside)
		verdict("A2 вокруг основания камни есть (8…30 из 40)", around >= 8 and around <= 30, "%d" % around)
		verdict("A3 камни лежат рядом с основанием (≤ 2.6 м от кромки)", far <= 2.6, "%.1f м" % far)
		verdict("A4 за башней камни мельче, чем перед ней", n_back > 0 and n_front > 0 and sc_back / float(maxi(n_back, 1)) < sc_front / float(maxi(n_front, 1)) - 0.05,
			"перед %.2f, за %.2f" % [sc_front / float(maxi(n_front, 1)), sc_back / float(maxi(n_back, 1))])
	else:
		verdict("A1 (ручка выкл.) камни остаются в основании башни", inside >= 10, "%d" % inside)
	# Чистое поле: камень остаётся в точке падения, обычного размера
	var field: Vector3 = at + Vector3(-22, 0, 0)
	var before: int = _Stone.stuck_total
	_shoot(field + Vector3(0, 0, 20), field, null)
	await gsec(3.0)
	var lp: Vector3 = _Stone.last_stuck_pos
	verdict("B1 ядро в поле оставляет камень в точке падения", _Stone.stuck_total == before + 1 and Vector2(lp.x - field.x, lp.z - field.z).length() < 0.1 and absf(_Stone.last_stuck_scale - 1.0) < 0.01,
		"камней +%d, масштаб %.2f" % [_Stone.stuck_total - before, _Stone.last_stuck_scale])
