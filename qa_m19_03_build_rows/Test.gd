extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 3: СТРОИТЕЛИ ВСТАЮТ РЯДАМИ, А НЕ КУЧЕЙ.
## 14 рабочих, пришедших на стройку кузницы с одной стороны, получали одну и ту
## же ближайшую точку стены и сбивались в ком у угла. Теперь у каждого место в
## ряду вдоль передней грани (Building.work_slot), не влезли — второй ряд.
## Проверяется: все дошли и строят; ближайшая пара не теснее 0.45 м; артель
## растянута вдоль грани; рядов не больше двух; ремонт готового здания — так же.
## A/B: knob=build_slots:0 — прежняя куча (вердикты судят свойство под ручкой).
## godot --headless --path . res://qa_m19_03_build_rows/Test.tscn -- nowait=1 [knob=build_slots:0]
const _CS := preload("res://scripts/ConstructionSite.gd")

func _init() -> void:
	STAND = "qa_m19_03_build_rows"

func _site(id: String, at: Vector3) -> Building:
	var site: Building = _CS.new()
	site.faction = P
	site.set("target_id", id)
	site.set("target_name", "Стенд")
	site.set("build_time", 100000.0)
	site.set("build_size", _UCfg.building_size(id))
	main.world_add(site)
	site.global_position = at
	return site

## [ближайшая пара м, размах по X м, число разных рядов по Z (шаг 0.3 м), строят]
func _measure(ws: Array, host: Node3D) -> Array:
	var mind := INF
	var x0 := INF
	var x1 := -INF
	var rows := {}
	var busy := 0
	for i in range(ws.size()):
		var a: Unit = ws[i]
		x0 = minf(x0, a.global_position.x)
		x1 = maxf(x1, a.global_position.x)
		rows[int(round((a.global_position.z - host.global_position.z) / 0.3))] = true
		if int(a.state) == int(Unit.State.BUILDING) and a.velocity.length() < 0.05:
			busy += 1
		for j in range(i + 1, ws.size()):
			mind = minf(mind, a.global_position.distance_to((ws[j] as Unit).global_position))
	return [mind, x1 - x0, rows.size(), busy]

func _cases() -> void:
	var on: bool = _Opt.build_slots
	print("build_slots = ", on)
	var at: Vector3 = flat_spot(40.0, 30.0)
	var site := _site("smithy", at)
	await frames(6)
	var ws: Array = []
	for i in range(14):
		var w := _unit("worker", P, at + Vector3(-9.0 + float(i % 4) * 0.6, 0, 7.0 + float(i / 4) * 0.6))
		ws.append(w)
	await frames(6)
	for w in ws:
		(w as Unit).call("command_build", site)
	await gsec(14.0)
	var m: Array = _measure(ws, site)
	print("  стройка: ближайшая пара %.2f м, размах %.2f м, рядов %d, строят %d/14" % m)
	verdict("A1 все 14 дошли и строят", int(m[3]) == 14, "строят %d" % int(m[3]))
	if on:
		verdict("A2 ближайшая пара не теснее 0.45 м", float(m[0]) >= 0.45, "%.2f м" % float(m[0]))
		verdict("A3 артель растянута вдоль грани (размах ≥ 3 м)", float(m[1]) >= 3.0, "%.2f м" % float(m[1]))
		verdict("A4 рядов не больше двух", int(m[2]) <= 2, "рядов %d" % int(m[2]))
	else:
		verdict("A2 (ручка выкл.) прежняя куча: пара теснее 0.45 м или размах < 3 м",
			float(m[0]) < 0.45 or float(m[1]) < 3.0, "пара %.2f, размах %.2f" % [float(m[0]), float(m[1])])
	# Двое ушли — места освободились, новичок встаёт в первый ряд
	if on:
		(ws[0] as Unit).command_move(at + Vector3(-15, 0, 12), false)
		(ws[1] as Unit).command_move(at + Vector3(-15, 0, 13), false)
		await gsec(3.0)
		var nw := _unit("worker", P, at + Vector3(8, 0, 8))
		await frames(4)
		nw.call("command_build", site)
		await gsec(8.0)
		var rest: Array = ws.slice(2)
		rest.append(nw)
		var m2: Array = _measure(rest, site)
		print("  после ухода двоих: пара %.2f м, рядов %d, строят %d/13" % [float(m2[0]), int(m2[2]), int(m2[3])])
		verdict("A5 место ушедшего занимает новый, строй цел", int(m2[3]) == 13 and float(m2[0]) >= 0.45 and int(m2[2]) <= 2,
			"строят %d, пара %.2f, рядов %d" % [int(m2[3]), float(m2[0]), int(m2[2])])
	# Ремонт готового здания — тот же контракт
	var bar := _bld("res://scripts/Barracks.gd", P, at + Vector3(0, 0, -14))
	await frames(8)
	bar.current_health = bar.max_health * 0.3
	var rs: Array = []
	for i in range(8):
		rs.append(_unit("worker", P, at + Vector3(-8.0 + float(i % 4) * 0.6, 0, -8.0 + float(i / 4) * 0.6)))
	await frames(6)
	for w in rs:
		(w as Unit).call("command_build", bar)
	await gsec(10.0)
	var m3: Array = _measure(rs, bar)
	print("  ремонт: ближайшая пара %.2f м, размах %.2f м, рядов %d, чинят %d/8" % m3)
	if on:
		verdict("B1 ремонтники рядом, не кучей", float(m3[0]) >= 0.45 and float(m3[1]) >= 2.4 and int(m3[3]) >= 7,
			"пара %.2f, размах %.2f, чинят %d" % [float(m3[0]), float(m3[1]), int(m3[3])])
