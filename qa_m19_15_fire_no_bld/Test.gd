extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 15: «ОГНЕННЫЕ СТРЕЛЫ» БЕЗ МНОЖИТЕЛЯ ПО ПОСТРОЙКАМ.
## Узел tower_3a ветки «Башни»: урон стрелков крыши +25 % по любой цели; по
## постройке он тот же, что по бойцу (множителя ×1.5 нет) — у башни, бараков и
## крепости. Описание узла про постройки не говорит. Обычный лучник в поле:
## узел башен и правка его выстрел не меняют.
## A/B: knob=fire_no_bld_mult:0 — по постройке ×1.5.
## godot --headless --path . res://qa_m19_15_fire_no_bld/Test.tscn -- nowait=1
const _TTech := preload("res://scripts/defense/TowerTech.gd")
const _Forge := preload("res://scripts/forge_config.gd")

func _init() -> void:
	STAND = "qa_m19_15_fire_no_bld"

func _cases() -> void:
	var on: bool = _Opt.fire_no_bld_mult
	print("fire_no_bld_mult = ", on)
	GameManager.truce_override = 0
	var at: Vector3 = flat_spot(100.0, 50.0)
	var tw := _bld("res://scripts/Tower.gd", P, at + Vector3(20, 0, 20)) as Castle
	var bar := _bld("res://scripts/Barracks.gd", P, at + Vector3(40, 0, 20)) as Castle
	var keep := _bld("res://scripts/Castle.gd", P, at + Vector3(65, 0, 20)) as Castle
	var foe_b := _bld("res://scripts/Barracks.gd", E, at + Vector3(20, 0, 45))
	var foe_u: Unit = _unit("warrior", E, at + Vector3(30, 0, 45))
	foe_u.set_tick(false)
	await frames(8)
	var ar: Unit = _unit("archer", P, at + Vector3(30, 0, 60))
	await frames(4)
	var d0: float = ar._strike_damage() + ar._upgrade_damage_bonus()
	var hosts: Array = [["башня", tw], ["бараки", bar], ["крепость", keep]]
	var before: Array = []
	for h in hosts:
		before.append(_TTech.roof_damage_mult(h[1], foe_u))
	GameManager.finish_research(P, "tower_3a")
	await frames(2)
	verdict("A0 «Огненные стрелы» изучены", _TTech.has(P, "3a"), "")
	var i := 0
	for h in hosts:
		var mu: float = _TTech.roof_damage_mult(h[1], foe_u)
		var mb: float = _TTech.roof_damage_mult(h[1], foe_b)
		print("  %s: множитель урона крыши до узла %.2f, после — по бойцу %.2f, по постройке %.2f" % [h[0], float(before[i]), mu, mb])
		verdict("A %s: +25 %% урона стрелков крыши остались" % h[0], is_equal_approx(mu - float(before[i]), _TTech.FIRE_DMG), "%.2f → %.2f" % [float(before[i]), mu])
		if on:
			verdict("B %s: по постройке тот же урон, что по бойцу (×1.5 нет)" % h[0], is_equal_approx(mb, mu), "%.2f = %.2f" % [mb, mu])
		else:
			verdict("B (ручка выкл.) %s: по постройке ×1.5" % h[0], is_equal_approx(mb, mu * _TTech.FIRE_BLD_MULT), "%.2f против %.2f" % [mb, mu])
		i += 1
	var desc: String = String((_Forge.UNITS["tower"]["3a"] as Dictionary).get("desc", ""))
	print("  описание узла: «%s»" % desc)
	verdict("C описание узла не обещает бонус по постройкам", not desc.to_lower().contains("постро") and not desc.contains("1.5") and not desc.contains("1,5"), desc)
	# Обычный лучник в поле: множителя по постройкам у него нет и не было,
	# узел башен его выстрел не меняет
	var d1: float = ar._strike_damage() + ar._upgrade_damage_bonus()
	print("  полевой лучник: урон выстрела до узла %.1f, после %.1f" % [d0, d1])
	verdict("D полевой лучник: узел башен и правка его урон не меняют", d0 > 0.0 and is_equal_approx(d0, d1), "%.1f = %.1f" % [d0, d1])
