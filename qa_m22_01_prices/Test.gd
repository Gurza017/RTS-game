extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026 (второе письмо): плавная цена башен, крутые ступени складов, дорогой верх кузницы.
## A/B: knob=tower_soft_price:0 knob=eco_steep:0 knob=forge_steep:0
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m22_01_prices"

func _sum(c: Dictionary) -> float:
	var s := 0.0
	for k in c: s += float(c[k])
	return s

func _cases() -> void:
	var on: bool = _Opt.tower_soft_price
	var pr: Array = []
	for i in range(30): pr.append(_sum(_UCfg.building_cost_scaled("tower", i)))
	var step_max := 0.0
	var mono := true
	for i2 in range(1, 30):
		step_max = maxf(step_max, pr[i2] / pr[i2 - 1])
		mono = mono and pr[i2] > pr[i2 - 1]
	verdict("A1 цена башни растёт с каждой, без удвоений", mono == on and (step_max < 1.35) == on, "наибольший шаг ×%.2f" % step_max)
	verdict("A2 десятая не дороже ×1.5, тринадцатая ощутимо дороже десятой", (pr[9] <= pr[0] * 1.5 and pr[12] >= pr[9] * 1.5 and pr[12] < pr[9] * 2.0) == on, "%.0f / %.0f / %.0f" % [pr[0], pr[9], pr[12]])
	verdict("A3 двадцать и тридцать башен достижимы", (pr[19] < pr[0] * 5.0 and pr[29] < pr[0] * 8.0) == on, "20-я %.0f, 30-я %.0f" % [pr[19], pr[29]])
	var p: Vector3 = flat_spot(60.0, 40.0)
	for k in range(11): _bld("res://scripts/Tower.gd", P, p + Vector3(4.0 + (k % 6) * 9.0, 0, 8.0 + (k / 6) * 12.0))
	await frames(4)
	# Без ручки живая цена всегда базовая: прежний ×2 до заказа не доходил вовсе
	verdict("A4 живая цена 12-й — по закону", absf(_sum(GameManager.build_cost_for(P, "tower")) - (pr[11] if on else pr[0])) < 1.0, "%.0f" % _sum(GameManager.build_cost_for(P, "tower")))
	var card: String = str(main.hud._building_card("tower"))
	verdict("A5 в карточке башни нет «10» и «11-й»", (not card.contains("11-й") and not card.contains("лимит")) == on, "")
	# Склады
	var es: bool = _Opt.eco_steep
	var a: Array = []
	for lv in range(5):
		GameManager.eco_levels[P] = {"wood": lv}
		a.append(_sum(GameManager.eco_cost(P, "wood")))
	var base: Array = (_UCfg.ECO_UPGRADES["wood"]["levels"] as Array).map(func(d): return float(d.get("cost_gold", 0)) + float(d.get("cost_stone", 0)) + float(d.get("cost_wood", 0)))
	verdict("B1 первая ступень склада дешевле прежней, последняя вдвое дороже", (a[0] < base[0] * 0.7 and a[4] > base[4] * 2.0) == es, str(a))
	GameManager.eco_levels[P] = {"wood": 0}
	var b0: float = _bank(P)
	GameManager.eco_buy(P, "wood")
	verdict("B2 списано ровно показанное", absf(b0 - _bank(P) - a[0]) < 1.0, "%.0f" % (b0 - _bank(P)))
	verdict("B3 найм и улучшения замка не тронуты", _sum(GameManager.eco_cost(P, "keep_stable")) == 2400.0 and _sum(GameManager.eco_cost(P, "train_spearman")) == 450.0, "")
	var F = preload("res://scripts/forge_config.gd")
	var fs: bool = _Opt.forge_steep
	verdict("C1 верх кузницы дороже, низ прежний", (F.row_cost_mult(5) > 3.5) == fs and F.row_cost_mult(1) == 0.6 and F.row_cost_mult(2) == 0.9, "ряд 5 ×%.1f" % F.row_cost_mult(5))
