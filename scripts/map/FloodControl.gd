extends Node
## ═════════════════════════════════════════════════════════════════════════════
## ПОЙМЫ И ШЛЮЗЫ СВОЕЙ КАРТЫ: ЗАТОПЛЕНИЕ И СБРОС ВОДЫ (ТЗ 08.12.2026)
## ═════════════════════════════════════════════════════════════════════════════
## Ручка perf_config.map_flood. Пойма — клетки слоя zone (1..4): низина с дном
## ниже зеркала. Залитая — глубокая вода (непроходима, сетка навигации без
## неё), сухая — по ней ходят (брод в пойме — мель). Состояние меняют:
##   • ШЛЮЗ (объект карты sluice): кнопка над ним, активна, пока рядом свой
##     боец (map_sluice_hold_r), с паузой между переключениями;
##   • ПАВОДОК ПО ЧАСАМ: zones[i].auto_min > 0 — пойма переключается каждые
##     столько минут партии.
## Вода поднимается/уходит map_flood_sec секунд (зеркало едет по высоте);
## проходимость меняется В КОНЦЕ: при подъёме — успеть выйти, кто остался в
## пойме — тонет (Unit.drown); при спаде дно открывается, когда вода ушла.
## После смены: признак воды клеток → ядро (ArmyCore.SetCustomWet), сетка
## навигации пересобирается, дороги орды (CustomWorld) и мини-карта — заново.
## Сеть: хост решает и рассылает (_net_begin), клиент просит (_net_request);
## состояние пойм едет в слепке (meta.custom_map.zones) — и в сейв, и
## подключившемуся.

const _CMap := preload("res://scripts/map/CustomMap.gd")
const _CWorld := preload("res://scripts/map/CustomWorld.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _GStep := preload("res://scripts/GameClockStep.gd")

var main: Node = null
## Номер поймы → {"to": bool, "t": float} — идущая смена
var _moving: Dictionary = {}
## Шлюзы: {"zone", "pos", "btn", "ready_at"}
var _sluices: Array = []
var _layer: CanvasLayer = null
var _clock: float = 0.0
var _next_auto: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var _hold_t: float = 0.0
## Стендам: сколько смен состояния применено и сколько бойцов утонуло
var applied: int = 0
var drowned: int = 0

func setup(p_main: Node) -> void:
	main = p_main
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var zs: Array = _CMap.zones_of(_CMap.data)
	for zi in range(1, _CMap.ZONE_MAX + 1):
		var am: float = float((zs[zi - 1] as Dictionary).get("auto_min", 0.0))
		_next_auto[zi] = am * 60.0 if am > 0.0 else 0.0
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	for o in _CMap.objects_of(_CMap.data, "sluice"):
		var z: int = clampi(int(o.get("zone", 1)), 1, _CMap.ZONE_MAX)
		if not _CWorld.zone_nodes.has(z):
			continue
		var x: float = float(o["x"])
		var zz: float = float(o["z"])
		var pos := Vector3(x, main.get_terrain_height(x, zz), zz)
		_make_marker(pos, z)
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(150.0, 30.0)
		btn.add_theme_font_size_override("font_size", 14)
		btn.pressed.connect(request_toggle.bind(z))
		btn.visible = false
		_layer.add_child(btn)
		if main.get("hud") != null and is_instance_valid(main.hud):
			(main.hud.extra_ui as Array).append(btn)
		_sluices.append({"zone": z, "pos": pos, "btn": btn, "ready_at": 0.0, "held": false})
	# Из слепка (сейв, сетевое приветствие): срок паводка и смена, шедшая в миг
	# снимка, — иначе после загрузки вода «замирала» в прежнем состоянии, а
	# паводок по часам отсчитывался заново
	if _Opt.map_flood_sync:
		for zi2 in range(1, _CMap.ZONE_MAX + 1):
			var zd: Dictionary = zs[zi2 - 1]
			if float(_next_auto[zi2]) > 0.0 and zd.has("auto_left") and float(zd["auto_left"]) > 0.0:
				_next_auto[zi2] = float(zd["auto_left"])
			if zd.has("moving_to"):
				var to: bool = bool(zd["moving_to"])
				zd.erase("moving_to")
				if to != is_flooded(zi2) and _CWorld.zone_nodes.has(zi2):
					_start(zi2, to, true)

func _make_marker(pos: Vector3, z: int) -> void:
	var world: Node3D = main.world_root()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.28, 0.16)
	for dx in [-0.9, 0.9]:
		var post := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.35, 2.6, 0.35)
		post.mesh = bm
		post.material_override = mat
		world.add_child(post)
		post.global_position = pos + Vector3(float(dx), 1.3, 0.0)
	var gate := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(1.9, 1.3, 0.18)
	gate.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.30, 0.20, 0.12)
	gate.material_override = gmat
	world.add_child(gate)
	gate.global_position = pos + Vector3(0.0, 1.5, 0.0)
	var lb := Label3D.new()
	lb.text = "Шлюз %d" % z
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.font_size = 48
	lb.pixel_size = 0.012
	lb.outline_size = 10
	world.add_child(lb)
	lb.global_position = pos + Vector3(0.0, 3.4, 0.0)

func is_flooded(z: int) -> bool:
	return z >= 1 and z <= _CMap.ZONE_MAX and bool(_CMap.zone_flooded[z])

func is_moving(z: int) -> bool:
	return _moving.has(z)

## Просьба переключить пойму (кнопка шлюза): клиент просит хост
func request_toggle(z: int) -> void:
	if z < 1 or z > _CMap.ZONE_MAX or _moving.has(z):
		return
	if GameManager.net_puppet:
		if multiplayer.has_multiplayer_peer():
			_net_request.rpc_id(1, z)
		return
	for s in _sluices:
		if int(s["zone"]) == z:
			s["ready_at"] = _clock + _Opt.map_sluice_cooldown
	begin(z, not is_flooded(z))

## Начать подъём (to = true) или спад воды поймы. Только хост/одиночная
func begin(z: int, to: bool) -> void:
	if z < 1 or z > _CMap.ZONE_MAX or _moving.has(z) or is_flooded(z) == to:
		return
	if not _CWorld.zone_nodes.has(z):
		return
	_start(z, to)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and multiplayer.get_peers().size() > 0:
		_net_begin.rpc(z, to)

func _start(z: int, to: bool, quiet: bool = false) -> void:
	_moving[z] = {"to": to, "t": 0.0}
	if _Opt.map_flood_sync:
		(_CMap.zones_of(_CMap.data)[z - 1] as Dictionary)["moving_to"] = to
	var node: MeshInstance3D = _CWorld.zone_nodes[z]
	node.visible = true
	print("[ПОЙМА %d] %s" % [z, "вода поднимается" if to else "вода уходит"])
	if DisplayServer.get_name() != "headless" and not quiet:
		AudioManager.play_horn()

## Стендам: просьба «от клиента» без сети (сторона просителя)
var fake_request_fac: int = -1
var requests_denied: int = 0

@rpc("any_peer", "call_remote", "reliable")
func _net_request(z: int) -> void:
	if fake_request_fac < 0 and not multiplayer.is_server():
		return
	if not _Opt.map_flood_sync:
		request_toggle(z)
		return
	# Просьба клиента — не доверенная: шлюз этой поймы обязан существовать,
	# отдохнуть после прошлого переключения, и рядом должен стоять боец ПРОСИТЕЛЯ
	# (на кнопке у клиента это проверяет его интерфейс — пакет можно послать и мимо)
	var fac: int = fake_request_fac
	if fac < 0:
		var ns: Node = get_tree().root.get_node_or_null("NetSession")
		var cl: Variant = (ns.get("_clients") as Dictionary).get(multiplayer.get_remote_sender_id()) if ns != null else null
		if not (cl is Dictionary):
			requests_denied += 1
			return
		fac = int((cl as Dictionary)["fac"])
	if z < 1 or z > _CMap.ZONE_MAX or _moving.has(z):
		requests_denied += 1
		return
	for s in _sluices:
		if int(s["zone"]) == z and _clock >= float(s["ready_at"]) and _held(s["pos"], fac):
			request_toggle(z)
			return
	requests_denied += 1

@rpc("authority", "call_remote", "reliable")
func _net_begin(z: int, to: bool) -> void:
	if z >= 1 and z <= _CMap.ZONE_MAX and _CWorld.zone_nodes.has(z) and not _moving.has(z):
		_start(z, to)
		if _Opt.map_flood_sync:
			for s in _sluices:
				if int(s["zone"]) == z:
					s["ready_at"] = maxf(float(s["ready_at"]), _clock + _Opt.map_sluice_cooldown)

## Состояние пойм одним числом: бит (z − 1) — пойма залита (идущая смена — её цель)
func state_mask() -> int:
	var mask: int = 0
	for z in range(1, _CMap.ZONE_MAX + 1):
		var fl: bool = is_flooded(z)
		if _moving.has(z):
			fl = bool((_moving[z] as Dictionary)["to"])
		if fl:
			mask |= 1 << (z - 1)
	return mask

## Клиент: состояние пойм хоста (досылка в событиях). Нужна тому, кто грузил мир,
## пока хост начинал смену: _net_begin ушёл в сцену, которой ещё не было
var net_synced: int = 0
func net_sync(mask: int) -> void:
	for z in range(1, _CMap.ZONE_MAX + 1):
		if not _CWorld.zone_nodes.has(z):
			continue
		var want: bool = (mask & (1 << (z - 1))) != 0
		if _moving.has(z):
			(_moving[z] as Dictionary)["to"] = want
		elif is_flooded(z) != want:
			apply(z, want)
			net_synced += 1

func _physics_process(delta: float) -> void:
	_clock += delta
	if not GameManager.net_puppet:
		for zi in range(1, _CMap.ZONE_MAX + 1):
			if float(_next_auto[zi]) > 0.0 and _clock >= float(_next_auto[zi]):
				var am: float = float((_CMap.zones_of(_CMap.data)[zi - 1] as Dictionary).get("auto_min", 0.0))
				_next_auto[zi] = float(_next_auto[zi]) + maxf(am, 0.5) * 60.0
				begin(zi, not is_flooded(zi))
			if _Opt.map_flood_sync and float(_next_auto[zi]) > 0.0:
				(_CMap.zones_of(_CMap.data)[zi - 1] as Dictionary)["auto_left"] = float(_next_auto[zi]) - _clock
	if _moving.is_empty():
		return
	var dur: float = maxf(_Opt.map_flood_sec, 0.1)
	var low: float = -(_CMap.ZONE_BED + 0.2)
	for z in _moving.keys():
		var m: Dictionary = _moving[z]
		m["t"] = float(m["t"]) + delta
		var k: float = clampf(float(m["t"]) / dur, 0.0, 1.0)
		var nv: Variant = _CWorld.zone_nodes.get(z)
		if nv == null or not is_instance_valid(nv):
			_moving.erase(z)
			continue
		var node: MeshInstance3D = nv
		node.position.y = lerpf(low, 0.0, k) if bool(m["to"]) else lerpf(0.0, low, k)
		if k >= 1.0:
			_moving.erase(z)
			apply(int(z), bool(m["to"]))

## Сменить состояние поймы сразу (конец подъёма/спада; стендам — напрямую)
func apply(z: int, flooded: bool) -> void:
	if z < 1 or z > _CMap.ZONE_MAX:
		return
	_CMap.zone_flooded[z] = flooded
	(_CMap.zones_of(_CMap.data)[z - 1] as Dictionary)["flooded"] = flooded
	(_CMap.zones_of(_CMap.data)[z - 1] as Dictionary).erase("moving_to")
	_CMap.refresh_wet()
	applied += 1
	if _CWorld.zone_nodes.has(z):
		var node: MeshInstance3D = _CWorld.zone_nodes[z]
		node.visible = flooded
		node.position.y = 0.0 if flooded else -(_CMap.ZONE_BED + 0.2)
	_CWorld.invalidate()
	# Поле дорог орды — сразу, в кадре затопления, а не первым запросом штаба
	if _Opt.map_field_core and main != null and is_instance_valid(main):
		_CWorld.key_point(main)
	if main != null and main.get("minimap") != null and is_instance_valid(main.minimap):
		main.minimap.set("_bake_row", 0)
		main.minimap.set("_baked", false)
	if GameManager.net_puppet:
		return
	if GameManager.army != null:
		GameManager.army.set_custom_wet(_CMap.wet)
		GameManager._forest_nav_rebuild()
	if flooded:
		_drown_zone(z)

func _drown_zone(z: int) -> void:
	var groups: Dictionary = {}
	for f in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN,
			Constants.FACTION_SIDE3, Constants.FACTION_SIDE4]:
		groups[Constants.unit_group(int(f))] = true
	for g in groups:
		for n in get_tree().get_nodes_in_group(String(g)):
			if n == null or not is_instance_valid(n):
				continue
			var u := n as Unit
			if u == null or u.is_dead() or u.garrisoned:
				continue
			var p: Vector3 = u.global_position
			if _CMap.zone_at(p.x, p.z) == z:
				u.drown(p)
				drowned += 1

## Кнопки шлюзов едут за своими шлюзами по экрану (интерфейс — по кадру)
func _process(delta: float) -> void:
	if _sluices.is_empty():
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	_hold_t -= delta
	var recheck: bool = _hold_t <= 0.0
	if recheck:
		_hold_t = 0.5
	var vp: Rect2 = get_viewport().get_visible_rect()
	for s in _sluices:
		var btn: Button = s["btn"]
		var pos: Vector3 = s["pos"]
		var z: int = int(s["zone"])
		var sp: Vector2 = cam.unproject_position(pos + Vector3(0.0, 4.2, 0.0))
		var lit: bool = GameManager.fog == null or not is_instance_valid(GameManager.fog) \
			or not bool(GameManager.fog.get("enabled")) or bool(GameManager.fog.call("is_lit", pos.x, pos.z))
		btn.visible = lit and not cam.is_position_behind(pos) and vp.grow(-20.0).has_point(sp)
		if not btn.visible:
			continue
		btn.position = sp - btn.size * 0.5
		if recheck:
			s["held"] = _held(pos, Constants.FACTION_PLAYER)
		var moving: bool = _moving.has(z)
		var wait: float = float(s["ready_at"]) - _clock
		if moving:
			btn.text = "Вода идёт…"
		elif wait > 0.0:
			btn.text = "Шлюз %d: %d с" % [z, int(ceil(wait))]
		else:
			btn.text = ("Спустить воду (%d)" if is_flooded(z) else "Затопить (%d)") % z
		btn.disabled = moving or wait > 0.0 or not bool(s["held"])
		btn.tooltip_text = "" if bool(s["held"]) else "Подведите своих бойцов к шлюзу"

## Свой боец у шлюза
func _held(pos: Vector3, fac: int) -> bool:
	var r2: float = _Opt.map_sluice_hold_r * _Opt.map_sluice_hold_r
	for n in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		var p: Vector3 = u.global_position
		if (p.x - pos.x) * (p.x - pos.x) + (p.z - pos.z) * (p.z - pos.z) <= r2:
			return true
	return false
