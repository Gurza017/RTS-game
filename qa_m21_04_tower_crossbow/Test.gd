extends "res://qa_lib/Base.gd"
## ТЗ 22.12.2026 (РАЗВОРОТ 18.12): башня 3-й ступени — один арбалет из набора Stronhold.
## A/B: knob=tower_l3_crossbow:0 — прежний рисунок, тоже один.
const _CMap := preload("res://scripts/map/CustomMap.gd")

func _init() -> void:
	STAND = "qa_m21_04_tower_crossbow"

func _tower(lv: int, at: Vector3) -> Building:
	var t: Building = _bld("res://scripts/Tower.gd", P, at)
	t.ballista_apply(true, 0)
	if lv > 0: t.fort_apply(lv)
	return t

func _cases() -> void:
	var on: bool = _Opt.tower_l3_crossbow
	var p: Vector3 = flat_spot(40.0, 20.0)
	var t2: Building = _tower(2, p + Vector3(5, 0, 8))
	var t3: Building = _tower(3, p + Vector3(20, 0, 8))
	await gsec(1.5)
	verdict("A1 на 3-й ступени один арбалет", t3._ballista.sprite2() == null and not t3._ballista.twin(), "")
	verdict("A2 рисунок — арбалет набора", t3._ballista.crossbow() == on, "")
	verdict("A3 2-я ступень не тронута", not t2._ballista.crossbow() and is_equal_approx((t2._ballista._sprite.mesh as QuadMesh).size.x, t2._ballista.SPRITE_M), "")
	var tex: Texture2D = t3._ballista._mat.get_shader_parameter("albedo_tex")
	verdict("A4 кадр арбалета 128 px", (tex.get_width() == 128) == on, "%d" % tex.get_width())
	var sid: int = _squad("warrior", E, p + Vector3(20, 0, 20), 12, 6)
	for u in _members(sid): u.set_tick(false)
	var f0: int = t3._ballista.frame_dir()
	await gsec(8.0)
	verdict("B1 арбалет стреляет", t3._ballista.shots >= 2 and t3._ballista.gun2_shots == 0, "выстрелов %d" % t3._ballista.shots)
	var d0: int = t3._ballista.frame_dir()
	verdict("B2 довернулся к цели (к камере)", d0 >= 2 and d0 <= 6, "кадр %d (был %d)" % [d0, f0])
