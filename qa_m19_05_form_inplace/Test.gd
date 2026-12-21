extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 5: КНОПКА СТРОЯ НЕ ТЯНЕТ АРМИЮ В ОДНУ ЛИНИЮ.
## Клик по плитке [1]/[2]/[3] при нескольких выделенных отрядах клал ВСЕ отряды
## на одну линию штатной ширины: армия, стоявшая эшелонами, разъезжалась на
## сотни метров. Теперь каждый отряд перестраивается на своём месте.
## Проверяется: 9 отрядов тремя эшелонами; после [2] и после [1] середина постов
## каждого отряда осталась у своего места, габарит группы поперёк курса не
## вырос, отряд не повернулся, режим запомнен для следующей протяжки ПКМ.
## A/B: knob=form_inplace_per_squad:0 — прежняя одна линия (габарит растёт).
## godot --headless --path . res://qa_m19_05_form_inplace/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m19_05_form_inplace"

## Точки разметки отряда (мерить slots, а не post_pos)
func _pts(sid: int) -> Array:
	var sl: Variant = (GameManager.squads.get(sid, {}) as Dictionary).get("slots")
	if sl != null and not (sl as Array).is_empty():
		return sl
	var out: Array = []
	for m in _members(sid):
		out.append((m as Unit).global_position)
	return out

func _post_mid(sid: int) -> Vector3:
	var acc := Vector3.ZERO
	var pts: Array = _pts(sid)
	for p in pts:
		acc += p as Vector3
	return acc / float(maxi(pts.size(), 1))

## Габарит разметки группы по X и по Z
func _extent(sids: Array) -> Vector2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sid in sids:
		for p0 in _pts(int(sid)):
			var p: Vector3 = p0
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.z))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.z))
	return hi - lo

## Габарит постов одного отряда
func _shape(sid: int) -> Vector2:
	return _extent([sid])

func _cases() -> void:
	var on: bool = _Opt.form_inplace_per_squad
	print("form_inplace_per_squad = ", on)
	var sm = main.get("selection_manager")
	if sm == null:
		sm = main.get("_selection_manager")
	var at: Vector3 = flat_spot(120.0, 90.0) + Vector3(60, 0, 45)
	var sids: Array = []
	var all: Array = []
	for e in range(3):
		for k in range(3):
			var sid: int = _squad("warrior", P, at + Vector3(-22.0 + float(k) * 22.0, 0, -14.0 + float(e) * 14.0), 30, 10)
			sids.append(sid)
			all.append_array(_members(sid))
	await frames(10)
	# Исходный строй — протяжкой каждому отряду (посты и курс на −Z)
	for sid in sids:
		var men: Array = _members(int(sid))
		var c: Vector3 = GameManager._centroid_of(men)
		sm._execute_line_formation(c + Vector3(-2.75, 0, 0), c + Vector3(2.75, 0, 0), false, men, true)
	await gsec(6.0)
	_select(all)
	await frames(4)
	var home: Dictionary = {}
	for sid in sids:
		home[sid] = _post_mid(int(sid))
	var ext0: Vector2 = _extent(sids)
	var shape0: Vector2 = _shape(int(sids[4]))
	print("  до: габарит группы %.1f × %.1f м" % [ext0.x, ext0.y])
	verdict("A0 кнопки строя доступны (2+ отряда)", bool(sm.form_buttons_enabled()), "")
	var res: Dictionary = {}
	for mode in [sm.FORM_DEEP, sm.FORM_WIDE]:
		sm.formation_mode = mode
		var ok: bool = bool(sm.reform_selection_in_place())
		await gsec(1.0)
		if not sm.form_inplace_parts.is_empty():
			var p0: Array = sm.form_inplace_parts[4]
			print("    линия отряда: ", p0[0], " → ", p0[1], " курс ", GameManager.squad_course(int(sids[4])), " бойцов ", (p0[2] as Array).size())
		var worst := 0.0
		for sid in sids:
			worst = maxf(worst, _post_mid(int(sid)).distance_to(home[sid]))
		var ext: Vector2 = _extent(sids)
		var sh: Vector2 = _shape(int(sids[4]))
		res[mode] = [ok, worst, maxf(ext.x, ext.y), sh]
		print("  режим %d: исполнено %s, худший сдвиг середины отряда %.1f м, габарит группы %.1f × %.1f м, форма отряда %.1f × %.1f м" % [
			int(mode), str(ok), worst, ext.x, ext.y, sh.x, sh.y])
	var big0: float = maxf(ext0.x, ext0.y)
	for mode in [sm.FORM_DEEP, sm.FORM_WIDE]:
		var r: Array = res[mode]
		var tag: String = "[2]" if mode == sm.FORM_DEEP else "[1]"
		verdict("A1 %s кнопка исполнена" % tag, bool(r[0]), "")
		if on:
			verdict("A2 %s отряды остались на своих местах (сдвиг середины ≤ 6 м)" % tag, float(r[1]) <= 6.0, "%.1f м" % float(r[1]))
			verdict("A3 %s группа не растянулась (габарит ≤ ×1.35)" % tag, float(r[2]) <= big0 * 1.35, "%.1f против %.1f м" % [float(r[2]), big0])
		else:
			verdict("A2 %s (ручка выкл.) прежняя одна линия: отряды уезжают или группа растёт" % tag,
				float(r[1]) > 6.0 or float(r[2]) > big0 * 1.35, "сдвиг %.1f, габарит %.1f против %.1f" % [float(r[1]), float(r[2]), big0])
	if on:
		var sd: Vector2 = (res[sm.FORM_DEEP] as Array)[3]
		var sw: Vector2 = (res[sm.FORM_WIDE] as Array)[3]
		verdict("A4 фронт отряда не сужается от нажатия к нажатию", sd.x >= shape0.x - 0.3 and sw.x >= shape0.x - 0.3,
			"было %.1f, после [2] %.1f, после [1] %.1f м" % [shape0.x, sd.x, sw.x])
		verdict("A5 режим запомнен для следующей протяжки", sm.formation_mode == sm.FORM_WIDE, "режим %d" % int(sm.formation_mode))
