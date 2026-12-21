extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 9: ЧИСЛА ПЕСОЧНИЦЫ НЕ ДЕЙСТВУЮТ МОЛЧА.
## «Копейщики как конница» = файл кнопки «КОНФИГ» (user://game_tuning.json:
## скорость 3.0, напор 5, урон 30, перезарядка 1.05). Пока файл действует,
## вверху экрана — плашка с путём; без файла плашки нет и копейщик — по конфигу.
## Файл владельца стенд не трогает: если он есть, блок C пропускается.
## D — совместный марш копейщиков, лучников и рыцарей на числах конфига идёт
## вровень; на числах файла (копейщик 3.0 м/с) копейщики уходят вперёд.
## godot --headless --path . res://qa_m18_09_tuning/Test.tscn -- nowait=1
const _GT := preload("res://scripts/GameTuning.gd")

func _init() -> void:
	STAND = "qa_m18_09_tuning"

func _banner() -> Label:
	return hud_node("TuningBanner") as Label

func _cases() -> void:
	print("\n═════ A. Без файла ═════")
	verdict("A1 числа песочницы не загружены — плашки нет", not _GT.loaded and _banner() == null, "")
	var sp: Unit = _unit("spearman", P, Vector3(120, 0, 120))
	await frames(2)
	var base_spd: float = float(_UCfg.STATS["spearman"]["movement_speed"])
	verdict("A2 копейщик по конфигу: скорость %.1f, напор %.1f" % [base_spd, float(_UCfg.STATS["spearman"]["push_force"])],
		is_equal_approx(sp.move_speed, base_spd) and is_equal_approx(sp.push_force, float(_UCfg.STATS["spearman"]["push_force"])),
		"скорость %.2f, напор %.2f" % [sp.move_speed, sp.push_force])

	print("\n═════ B. Плашка при загруженных числах ═════")
	_GT.loaded = true
	main.hud.call("_tuning_banner")
	await pf(2)
	var b := _banner()
	verdict("B1 плашка видна и называет файл", b != null and b.is_visible_in_tree()
		and b.text.find("game_tuning.json") >= 0, b.text if b != null else "")
	if b != null:
		main.hud.remove_child(b)
		b.queue_free()
	_GT.loaded = false

	print("\n═════ C. Полная цепочка: файл → боец → плашка ═════")
	if FileAccess.file_exists(_GT.PATH):
		print("  у владельца есть свой файл — блок C пропущен, файл не тронут")
		return
	_GT.write({"stats": {"spearman": {"move_speed": 3.0, "push_force": 5.0}}})
	_GT.load_and_apply(true)
	var sp2: Unit = _unit("spearman", P, Vector3(124, 0, 120))
	await frames(2)
	main.hud.call("_tuning_banner")
	await pf(2)
	var ok_c: bool = _GT.loaded and is_equal_approx(sp2.move_speed, 3.0) and _banner() != null
	_GT.remove_file()
	_GT.load_and_apply(true)
	var sp3: Unit = _unit("spearman", P, Vector3(128, 0, 120))
	await frames(2)
	verdict("C1 файл действует: копейщик 3.0 м/с и плашка", ok_c, "")
	verdict("C2 файл удалён: следующий копейщик по конфигу", not _GT.loaded and is_equal_approx(sp3.move_speed, base_spd)
		and not FileAccess.file_exists(_GT.PATH), "скорость %.2f" % sp3.move_speed)
	await _block_d()

func _centre(sid: int) -> Vector3:
	var m: Array = _members(sid)
	var c := Vector3.ZERO
	for u in m:
		c += (u as Unit).position
	return c / maxf(1.0, float(m.size()))

## Наибольший разрыв пройденного пути между отрядами на ходу (м)
func _march_gap(sids: Array, dx: float) -> float:
	var all: Array = []
	for sd in sids:
		all.append_array(_members(sd))
	_select(all)
	main.selection_manager._issue_formation_move(_centre(sids[0]) + Vector3(dx, 0, 6))
	await frames(3)
	var x0s: Array = []
	for sd2 in sids:
		x0s.append(_centre(sd2).x)
	var gap := 0.0
	for _k in range(60 * 14):
		await get_tree().physics_frame
		var lo := INF
		var hi := -INF
		for i in sids.size():
			var adv: float = absf(_centre(sids[i]).x - float(x0s[i]))
			lo = minf(lo, adv)
			hi = maxf(hi, adv)
		gap = maxf(gap, hi - lo)
	return gap

func _block_d() -> void:
	print("\n═════ D. Совместный марш ═════")
	var o: Vector3 = flat_spot(100.0, 40.0)
	if not o.is_finite():
		verdict("D0 сухая площадка", false, "")
		return
	for n in get_tree().get_nodes_in_group("all_units"):
		(n as Node).queue_free()
	await frames(2)
	var sids: Array = [_squad("spearman", P, o + Vector3(10, 0, 10), 9), _squad("archer", P, o + Vector3(10, 0, 16), 9),
		_squad("warrior", P, o + Vector3(10, 0, 22), 6)]
	await frames(4)
	Engine.time_scale = 4.0
	var g_cfg: float = await _march_gap(sids, 60.0)
	await gsec(6.0)
	for u in _members(sids[0]):
		(u as Unit).move_speed = 3.0      # число файла песочницы 30.11
	var g_file: float = await _march_gap(sids, -60.0)
	Engine.time_scale = 1.0
	verdict("D1 на числах конфига отряды идут вровень (разрыв < 6 м)", g_cfg < 6.0, "%.2f м" % g_cfg)
	verdict("D2 числа файла дают отрыв копейщиков (разрыв вдвое больше)", g_file > g_cfg * 2.0,
		"конфиг %.2f м, файл %.2f м" % [g_cfg, g_file])
