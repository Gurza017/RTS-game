extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 14: БРОД С ГЛУБИНОЙ СТРОЯ (ручка ford_keep_depth).
## Вход и выход брода считались только по смещению бойца ВДОЛЬ русла: все
## шеренги колонки получали одну точку, и строй на переправе складывался.
## A — точки входа/выхода бойцов разнесены как строй (и A/B: без ручки слиплись);
## B — отряд переходит, не сплющиваясь, и встаёт на разметку за рекой.
## godot --headless --path . res://qa_m18_14_ford_depth/Test.tscn -- nowait=1
const N := 60
const FILES := 6          # шеренг в глубину (поперёк русла)

func _init() -> void:
	STAND = "qa_m18_14_ford_depth"

func _nn_med(pts: Array) -> float:
	var out: Array = []
	for i in range(pts.size()):
		var b := INF
		for j in range(pts.size()):
			if j != i:
				b = minf(b, (pts[i] as Vector2).distance_to(pts[j]))
		out.append(b)
	out.sort()
	return float(out[out.size() / 2]) if not out.is_empty() else -1.0

func _spread_x(pts: Array) -> float:
	var lo := INF
	var hi := -INF
	for p in pts:
		lo = minf(lo, (p as Vector2).x)
		hi = maxf(hi, (p as Vector2).x)
	return hi - lo

func _bodies(sid: int) -> Array:
	var out: Array = []
	for u in _members(sid):
		out.append(Vector2((u as Unit).position.x, (u as Unit).position.z))
	return out

## Старт отряда ВНЕ полосы брода (иначе дороги через брод нет — оба конца в
## полосе): блок FILES×(N/FILES) у берега на проходимом месте, z по обе стороны
func _start_z(x0: float) -> float:
	for zc in [24.0, -30.0, 28.0, -34.0, 34.0, -40.0]:
		var z0: float = float(main.FORD_Z) + zc
		var ok := true
		for i in N:
			if not GameManager.is_passable(x0 + float(i % FILES) * 0.58, z0 + float(i / FILES) * 0.58):
				ok = false
				break
		if ok and not main.in_ford_walk(z0) and not main.in_ford_walk(z0 + 5.8):
			return z0
	return INF

## Один переход: отряд с правого берега на левый приказом игрока
func _cross(on: bool) -> Dictionary:
	_Opt.ford_keep_depth = on
	var axis: float = main.river_x(float(main.FORD_Z))
	var x0: float = axis + float(main.RIVER_HALF_W) + float(main.RIVER_BANK) + 6.0
	var z0: float = _start_z(x0)
	if not is_finite(z0):
		return {}
	var sid: int = GameManager.new_squad(P, "spearman")
	for i in N:
		GameManager.add_to_squad(sid, _unit("spearman", P,
			Vector3(x0 + float(i % FILES) * 0.58, 0, z0 + float(i / FILES) * 0.58)))
	await pf(6)
	var start: Array = _bodies(sid)
	_select(_members(sid))
	var goal := Vector3(axis - float(main.RIVER_HALF_W) - float(main.RIVER_BANK) - 14.0, 0, float(main.FORD_Z))
	main.selection_manager.order_at_world(goal, false)
	# Приказ раздаётся порциями — ждём, пока у всех есть дорога через брод
	var ins: Array = []
	var outs: Array = []
	for k in range(180):
		await pf(1)
		ins.clear()
		outs.clear()
		for u in _members(sid):
			var un := u as Unit
			var fi: int = un._route_ford_i
			if fi >= 0 and fi + 1 < un._route.size():
				ins.append(Vector2(un._route[fi].x, un._route[fi].z))
				outs.append(Vector2(un._route[fi + 1].x, un._route[fi + 1].z))
		if ins.size() >= N:
			break
	var res := {"sid": sid, "routed": ins.size(), "in_nn": _nn_med(ins), "out_nn": _nn_med(outs),
		"in_dx": _spread_x(ins), "start_dx": _spread_x(start), "start_nn": _nn_med(start)}
	# Переход: худшая (наименьшая) медиана соседа и худшая глубина строя, пока
	# отряд в русле; затем ждём прибытия
	var worst_nn := INF
	var tight_max := 0.0
	var t0: float = Unit.game_sec
	var arrived := false
	while Unit.game_sec - t0 < 70.0:
		await pf(10)
		var b: Array = _bodies(sid)
		var cx := 0.0
		for p in b:
			cx += (p as Vector2).x
		cx /= float(maxi(b.size(), 1))
		if absf(cx - axis) < float(main.RIVER_HALF_W) + float(main.RIVER_BANK) + 3.0:
			worst_nn = minf(worst_nn, _nn_med(b))
			var tight := 0
			for i in range(b.size()):
				for j in range(b.size()):
					if j != i and (b[i] as Vector2).distance_to(b[j]) < 0.30:
						tight += 1
						break
			tight_max = maxf(tight_max, 100.0 * float(tight) / float(b.size()))
		var moving := 0
		for u in _members(sid):
			if (u as Unit).state == Unit.State.MOVING:
				moving += 1
		if moving == 0 and cx < axis - float(main.RIVER_HALF_W):
			arrived = true
			break
	res["worst_nn"] = worst_nn
	res["tight_max"] = tight_max
	res["arrived"] = arrived
	res["sec"] = Unit.game_sec - t0
	res["alive"] = _members(sid).size()
	var off_post := 0.0
	var posts: Array = []
	for u in _members(sid):
		var un := u as Unit
		posts.append(Vector2(un.post_pos.x, un.post_pos.z))
		off_post = maxf(off_post, Vector2(un.position.x - un.post_pos.x, un.position.z - un.post_pos.z).length())
	res["off_post"] = off_post
	res["post_nn"] = _nn_med(posts)
	res["end_nn"] = _nn_med(_bodies(sid))
	for u in _members(sid):
		(u as Node).queue_free()
	await pf(6)
	return res

func _cases() -> void:
	verdict("0 река и брод на карте есть", main.river_live() and main.has_method("river_x"), "")
	if not main.river_live():
		return
	var saved: bool = _Opt.ford_keep_depth
	print("\n═════ A. Точки входа и выхода брода ═════")
	var a: Dictionary = await _cross(true)
	var b: Dictionary = await _cross(false)
	_Opt.ford_keep_depth = saved
	verdict("00 площадка старта вне полосы брода нашлась", not a.is_empty() and not b.is_empty(), "")
	if a.is_empty() or b.is_empty():
		return
	print("  с правкой: вход — сосед %.2f м, разнос поперёк русла %.2f м; выход — сосед %.2f м | без: вход %.2f м, разнос %.2f м" % [
		float(a["in_nn"]), float(a["in_dx"]), float(a["out_nn"]), float(b["in_nn"]), float(b["in_dx"])])
	verdict("A0 дорогу через брод получили все бойцы", int(a["routed"]) == N and int(b["routed"]) == N, "%d и %d из %d" % [int(a["routed"]), int(b["routed"]), N])
	verdict("A1 точки входа разнесены как строй (сосед ≥ 0.40 м)", float(a["in_nn"]) >= 0.40, "%.2f м при строе %.2f м" % [float(a["in_nn"]), float(a["start_nn"])])
	verdict("A2 точки выхода разнесены как строй (сосед ≥ 0.40 м)", float(a["out_nn"]) >= 0.40, "%.2f м" % float(a["out_nn"]))
	verdict("A3 глубина строя сохранена во входе (разнос поперёк русла ≥ 0.8 глубины строя)",
		float(a["in_dx"]) >= 0.8 * float(a["start_dx"]), "%.2f м из %.2f м" % [float(a["in_dx"]), float(a["start_dx"])])
	verdict("A4 A/B: без ручки шеренги колонки сходятся в одну точку (сосед < 0.10 м)", float(b["in_nn"]) < 0.10, "%.2f м" % float(b["in_nn"]))
	print("\n═════ B. Переход и прибытие ═════")
	print("  в русле: худшая медиана соседа с правкой %.2f м (тесных до %.0f %%), без %.2f м (до %.0f %%); переход %.0f / %.0f с" % [
		float(a["worst_nn"]), float(a["tight_max"]), float(b["worst_nn"]), float(b["tight_max"]), float(a["sec"]), float(b["sec"])])
	verdict("B1 отряд перешёл и встал (все живы, никто не идёт)", bool(a["arrived"]) and int(a["alive"]) == N, "за %.0f с, живых %d" % [float(a["sec"]), int(a["alive"])])
	verdict("B2 в русле строй не теснее, чем без правки", float(a["worst_nn"]) >= float(b["worst_nn"]) - 0.03,
		"%.2f против %.2f м" % [float(a["worst_nn"]), float(b["worst_nn"])])
	verdict("B3 за рекой все на своих постах (≤ 1.0 м), посты — строем", float(a["off_post"]) <= 1.0 and float(a["post_nn"]) >= 0.40,
		"дальний от поста %.2f м, сосед поста %.2f м, сосед тела %.2f м" % [float(a["off_post"]), float(a["post_nn"]), float(a["end_nn"])])
	verdict("B4 переход не дольше, чем без правки (+15 %)", float(a["sec"]) <= float(b["sec"]) * 1.15 + 1.0, "%.0f против %.0f с" % [float(a["sec"]), float(b["sec"])])
