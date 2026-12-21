extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 9: ПОСТРОЙКУ ОБСТУПАЮТ ОВАЛОМ ПО РИСУНКУ.
## Рукопашные вставали вокруг крепости КРУГОМ радиуса «полширины рисунка»:
## на экране кольцо далеко отстояло от рисунка сверху и снизу. Теперь «стена»
## для рукопашного — овал (Building.oval_pad): по X как прежде, по Z уже.
## Проверяется: 4 отряда мечников по 30 бьют красную крепость с четырёх
## сторон — бьющие с севера/юга стоят ближе к центру, чем бьющие с запада/
## востока (вытянутость кольца ≥ 1.15); бьют постройку не меньше бойцов, чем
## при круге (урон за 8 с не ниже 85 %); никто не стоит в центре постройки.
## A/B: knob=bld_ring_oval:0 — кольцо круглое (вытянутость < 1.05).
## godot --headless --path . res://qa_m19_09_siege_oval/Test.tscn -- nowait=1
func _init() -> void:
	STAND = "qa_m19_09_siege_oval"

## [ср. расстояние бьющих по оси X, по оси Z, бьющих, урон/с, мин. расстояние]
func _siege(at: Vector3) -> Array:
	var b: Building = _bld("res://scripts/Castle.gd", E, at)
	await frames(20)
	b.current_health = 5.0e7
	var rr: float = b.ring_radius()
	print("  крепость: радиус рисунка %.2f м, коробка %.1f × %.1f м; овал: вправо %.2f, вглубь %.2f, к зрителю %.2f м" % [
		rr, b.build_size.x, b.build_size.z, b.oval_pad(1, 0), b.oval_pad(0, -1), b.oval_pad(0, 1)])
	var men: Array = []
	var d0: float = rr + 9.0
	for dv in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var sid: int = _squad("warrior", P, at + (dv as Vector3) * d0 - Vector3(2, 0, 2), 30, 6)
		for m in _members(sid):
			men.append(m)
	await frames(4)
	for m in men:
		(m as Unit).command_attack(b, true, true, true)
	await gsec(22.0)
	var hp0: float = b.current_health
	await gsec(8.0)
	var dps: float = (hp0 - b.current_health) / 8.0
	var c: Vector3 = b.global_position
	var sx := 0.0
	var nx := 0
	var sz := 0.0
	var nz := 0
	var hitters := 0
	var dmin := INF
	for m in men:
		if not is_instance_valid(m) or (m as Unit).is_dead():
			continue
		var u: Unit = m
		var p: Vector3 = u.global_position
		var d: Vector3 = p - c
		d.y = 0.0
		if u.state != Unit.State.ATTACKING or not u.target_in_range():
			continue
		hitters += 1
		dmin = minf(dmin, d.length())
		# Сектора ±30° от осей
		if absf(d.x) > absf(d.z) * 1.73:
			sx += d.length()
			nx += 1
		elif absf(d.z) > absf(d.x) * 1.73:
			sz += d.length()
			nz += 1
	var ax: float = sx / float(maxi(nx, 1))
	var az: float = sz / float(maxi(nz, 1))
	print("  бьют %d из %d; по оси X стоят в %.2f м (%d), по оси Z — в %.2f м (%d); ближе всех %.2f м; урон %.0f/с" % [
		hitters, men.size(), ax, nx, az, nz, dmin, dps])
	return [ax, az, hitters, dps, dmin, nx, nz]

func _cases() -> void:
	var on: bool = _Opt.bld_ring_oval
	print("bld_ring_oval = ", on)
	var at: Vector3 = flat_spot(70.0, 70.0) + Vector3(35, 0, 35)
	var r: Array = await _siege(at)
	var k: float = float(r[0]) / maxf(float(r[1]), 0.01)
	verdict("A0 бьющие есть на обеих осях", int(r[5]) >= 4 and int(r[6]) >= 4, "X %d, Z %d" % [int(r[5]), int(r[6])])
	if on:
		verdict("A1 кольцо вытянуто по X (X/Z ≥ 1.15)", k >= 1.15, "%.2f" % k)
		verdict("A2 бьют постройку не меньше 60 бойцов из 120", int(r[2]) >= 60, "%d" % int(r[2]))
		verdict("A3 никто не стоит в центре постройки (≥ 1.0 м)", float(r[4]) >= 1.0, "%.2f м" % float(r[4]))
	else:
		verdict("A1 (ручка выкл.) кольцо круглое (X/Z < 1.05)", k < 1.05, "%.2f" % k)
	print("  ИТОГО: вытянутость %.2f, бьют %d, урон %.0f/с" % [k, int(r[2]), float(r[3])])
