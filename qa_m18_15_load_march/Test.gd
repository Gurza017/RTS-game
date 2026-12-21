extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 15: ЗАГРУЗКА СЕЙВА, СНЯТОГО НА МАРШЕ (ручка
## load_march_to_post). move_target на марше — угол дороги (вход в брод), а
## загрузка выдавала ход в него, и command_move делал его ПОСТОМ: отряд после
## загрузки собирался в комок. Теперь боец идёт к сохранённому посту.
## A — посты после загрузки те же, что в файле (и A/B: без ручки постом
## становится угол дороги; комок давала пара с правкой 14 — слипшиеся углы);
## B — загруженный отряд доходит и встаёт строем; C — стоящий отряд не тронут.
## godot --headless --path . res://qa_m18_15_load_march/Test.tscn -- nowait=1
const _SLM := preload("res://scripts/SaveLoadManager.gd")
const N := 60
const FILES := 6

func _init() -> void:
	STAND = "qa_m18_15_load_march"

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

func _posts(sid: int) -> Array:
	var out: Array = []
	for u in _members(sid):
		out.append(Vector2((u as Unit).post_pos.x, (u as Unit).post_pos.z))
	return out

func _centre(pts: Array) -> Vector2:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	return c / float(maxi(pts.size(), 1))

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

func _spawn(x0: float, z0: float) -> int:
	var sid: int = GameManager.new_squad(P, "spearman")
	for i in N:
		GameManager.add_to_squad(sid, _unit("spearman", P, Vector3(x0 + float(i % FILES) * 0.58, 0, z0 + float(i / FILES) * 0.58)))
	return sid

func _cases() -> void:
	verdict("0 река и брод на карте есть", main.river_live(), "")
	if not main.river_live():
		return
	var saved: bool = _Opt.load_march_to_post
	var axis: float = main.river_x(float(main.FORD_Z))
	var bank: float = float(main.RIVER_HALF_W) + float(main.RIVER_BANK)
	# Идущий отряд (через брод) и стоящий в стороне
	var z0: float = _start_z(axis + bank + 6.0)
	verdict("00 площадка старта вне полосы брода нашлась", is_finite(z0), "")
	if not is_finite(z0):
		return
	var sid: int = _spawn(axis + bank + 6.0, z0)
	# Стоящий — на расчищенной косе у брода
	# (по другую сторону полосы от идущего — тот его не толкает)
	var idle_sid: int = _spawn(axis + bank + 5.0, float(main.FORD_Z) - signf(z0 - float(main.FORD_Z)) * 14.0 - 2.9)
	await gsec(2.0)
	_select(_members(sid))
	main.selection_manager.order_at_world(Vector3(axis - bank - 14.0, 0, float(main.FORD_Z)), false)
	# Ждём, пока все в пути и у всех текущая цель — угол дороги, а не пост
	var on_wp := 0
	for k in range(240):
		await pf(1)
		on_wp = 0
		for u in _members(sid):
			var un := u as Unit
			if un.state == Unit.State.MOVING and Vector2(un.move_target.x - un.post_pos.x, un.move_target.z - un.post_pos.z).length() > 3.0:
				on_wp += 1
		if on_wp >= N:
			break
	await gsec(1.5)
	var posts0: Array = _posts(sid)
	var mts: Array = []
	for u in _members(sid):
		mts.append(Vector2((u as Unit).move_target.x, (u as Unit).move_target.z))
	print("\n═════ A. Посты после загрузки ═════")
	print("  перед сейвом: идут к углу дороги %d из %d; сосед поста %.2f м, сосед цели хода %.2f м" % [on_wp, N, _nn_med(posts0), _nn_med(mts)])
	verdict("A0 сейв снят на марше: у всех цель хода — угол дороги, не пост", on_wp == N, "%d из %d" % [on_wp, N])
	# Место стоящего — в момент сейва (без приказа он сам смыкается в уставной строй)
	var idle_before: Array = []
	for u in _members(idle_sid):
		idle_before.append(Vector2((u as Unit).position.x, (u as Unit).position.z))
	var state: Dictionary = _SLM.capture(main)
	var c0: Vector2 = _centre(posts0)

	# ── без правки (A/B) ──
	_Opt.load_march_to_post = false
	_SLM.apply(main, state)
	await pf(8)
	var sid_off: int = int(_SLM.last_sid_map.get(sid, -1))
	var p_off: Array = _posts(sid_off)
	var nn_off: float = _nn_med(p_off)
	var d_off: float = _centre(p_off).distance_to(c0)

	# ── с правкой ──
	_Opt.load_march_to_post = true
	_SLM.apply(main, state)
	await pf(8)
	var sid_on: int = int(_SLM.last_sid_map.get(sid, -1))
	var idle_on: int = int(_SLM.last_sid_map.get(idle_sid, -1))
	var p_on: Array = _posts(sid_on)
	var idle_now: Array = []
	var idle_moving := 0
	for u in _members(idle_on):
		idle_now.append(Vector2((u as Unit).position.x, (u as Unit).position.z))
		if (u as Unit).state == Unit.State.MOVING:
			idle_moving += 1
	var drift: float = _centre(idle_now).distance_to(_centre(idle_before))
	var moving := 0
	for u in _members(sid_on):
		if (u as Unit).state == Unit.State.MOVING:
			moving += 1
	verdict("A1 отряд восстановлен целиком и идёт", _members(sid_on).size() == N and moving >= N - 2, "бойцов %d, идут %d" % [_members(sid_on).size(), moving])
	verdict("A2 посты после загрузки — строем, как в файле (сосед ≥ 0.9 прежнего)", _nn_med(p_on) >= 0.9 * _nn_med(posts0),
		"%.2f м, в файле %.2f м" % [_nn_med(p_on), _nn_med(posts0)])
	verdict("A3 посты там же, где были (центр сдвинут ≤ 1 м)", _centre(p_on).distance_to(c0) <= 1.0, "%.2f м" % _centre(p_on).distance_to(c0))
	verdict("A4 A/B: без ручки постом становится угол дороги (центр постов ушёл > 3 м)", d_off > 3.0,
		"центр ушёл на %.1f м, сосед поста %.2f м" % [d_off, nn_off])

	print("\n═════ B. Загруженный отряд доходит ═════")
	var t0: float = Unit.game_sec
	var arrived := false
	while Unit.game_sec - t0 < 70.0:
		await pf(10)
		var mv := 0
		for u in _members(sid_on):
			if (u as Unit).state == Unit.State.MOVING:
				mv += 1
		if mv == 0:
			arrived = true
			break
	var worst := 0.0
	var bodies: Array = []
	for u in _members(sid_on):
		var un := u as Unit
		bodies.append(Vector2(un.position.x, un.position.z))
		worst = maxf(worst, Vector2(un.position.x - un.post_pos.x, un.position.z - un.post_pos.z).length())
	verdict("B1 отряд дошёл и встал", arrived and _members(sid_on).size() == N, "за %.0f с" % (Unit.game_sec - t0))
	verdict("B2 все на своих постах (≤ 1.0 м), стоят строем (сосед ≥ 0.40 м)", worst <= 1.0 and _nn_med(bodies) >= 0.40,
		"дальний от поста %.2f м, сосед %.2f м" % [worst, _nn_med(bodies)])
	verdict("B3 отряд за рекой, у точки приказа", _centre(bodies).x < axis - bank, "центр x=%.1f, ось %.1f" % [_centre(bodies).x, axis])

	print("\n═════ C. Стоящий отряд ═════")
	verdict("C1 стоявший отряд после загрузки стоит там же (центр ≤ 0.5 м), хода ему не выдано", _members(idle_on).size() == N and idle_moving <= 6 and drift <= 0.5,
		"бойцов %d, идут %d, центр сдвинут на %.2f м" % [_members(idle_on).size(), idle_moving, drift])
	_Opt.load_march_to_post = saved
