extends RefCounted
## ═════════════════════════════════════════════════════════════════════════════
## МИР СВОЕЙ КАРТЫ: ЗЕМЛЯ, ВОДА, ПРИРОДА, СТАРТ ПАРТИИ, ДОРОГИ ОРДЫ
## (ТЗ 08.12.2026, редактор карт; данные — scripts/map/CustomMap.gd)
## ═════════════════════════════════════════════════════════════════════════════
## Зовётся из Main ВМЕСТО генератора, когда CustomMap.on:
##   build_terrain  — земля одним индексированным мешем по сетке карты;
##   build_world    — зеркала воды (русло, мель брода, поймы), деревья, кусты,
##                    декор (в Main._ready, до start_game — как у генератора);
##   spawn_resources / spawn_objects — кучи руды, рудники, лагерь орды, логова,
##                    постройки и отряды сторон (в Main.start_game);
##   start_flood    — узел пойм и шлюзов (FloodControl).
## И отвечает на вопросы орды и ИИ о карте (ручка horde_map_adapt): поле
## расстояний по клеткам от лагеря орды — достижимость цели, ключевая
## переправа (Main.ford_point), маршрут штурма, точка входа волны.
## Всё статическое: карта одна на партию, как и CustomMap.

const _CMap := preload("res://scripts/map/CustomMap.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _Spawn := preload("res://scripts/spawn_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const _BB := preload("res://scripts/BillboardUtil.gd")

## Шаг решётки вершин земли, м (половина клетки карты)
const LATTICE := 1.0
## Зеркало воды ниже сухой кромки на столько метров (как у реки генератора:
## RIVER_DEPTH × WATER_DROP − 0.02)
const MIRROR_DROP := 0.28
## Мель брода: зеркало над дном на несколько сантиметров
const FORD_MIRROR_DROP := 0.02
## Крутизна между центрами соседних клеток, с которой клетка считается обрывом
## в поле расстояний (ядро считает точнее — по своей маске; это оценка)
const STEEP_DH := 0.9
## Шаг точек маршрута штурма, клеток
const ROUTE_STEP_CELLS := 18

## Зеркала пойм: номер поймы → MeshInstance3D (двигает FloodControl)
static var zone_nodes: Dictionary = {}
static var flood: Node = null
static var mines: Array = []

static var _field: PackedInt32Array = PackedInt32Array()
static var _field_ok: bool = false
static var _field_src: int = -1
static var _key: Vector3 = Vector3.INF
static var _key_ok: bool = false

static func slot_faction(slot: int) -> int:
	match slot:
		0: return Constants.FACTION_PLAYER
		1: return Constants.FACTION_ENEMY
		2: return Constants.FACTION_SIDE3
		3: return Constants.FACTION_SIDE4
	return Constants.FACTION_GOBLIN

static func side_in_match(main, f: int) -> bool:
	if f == Constants.FACTION_PLAYER:
		return true
	if f == Constants.FACTION_ENEMY:
		return bool(main.red_in_match())
	if f == Constants.FACTION_GOBLIN:
		return _Opt.goblin_village and has_camp()
	return Constants.extra_sides.has(f)

static func has_camp() -> bool:
	return not _CMap.objects_of(_CMap.data, "camp").is_empty()

static func camp_point(main) -> Vector3:
	var cs: Array = _CMap.objects_of(_CMap.data, "camp")
	var x := 0.0
	var z := 0.0
	if not cs.is_empty():
		x = float(cs[0]["x"])
		z = float(cs[0]["z"])
	var q: Vector2 = _CMap.nearest_dry(x, z)
	if q.is_finite():
		x = q.x
		z = q.y
	return Vector3(x, main.get_terrain_height(x, z), z)

static func mine_spots() -> Array:
	var out: Array = []
	for o in _CMap.objects_of(_CMap.data, "mine"):
		out.append(Vector3(float(o["x"]), 0.0, float(o["z"])))
	return out

# ═════════════════════════════════════════════════════════════════════════════
# ЗЕМЛЯ
# ═════════════════════════════════════════════════════════════════════════════
static func _rect(tile: Vector2i, cols: int, rows: int, px: int) -> Vector4:
	var e: float = 0.5 / float(px)
	return Vector4((float(tile.x) + e) / float(cols), (float(tile.y) + e) / float(rows),
		(float(tile.x) + 1.0 - e) / float(cols), (float(tile.y) + 1.0 - e) / float(rows))

static func _tex(path: String) -> Texture2D:
	return load(path) as Texture2D if ResourceLoader.exists(path) else null

## ЛАГЕРЬ ОРДЫ НЕ У ПОРОГА БАЗЫ (ТЗ 15.12.2026, п. 1): ближе стольких метров
## к любому старту лагерь отодвигается прочь (вдоль линии «старт → лагерь»,
## в пределах карты). На «Шлюзовой долине» лагерь стоял в 87 м от старта
## союзника-красного: хижины орды — в 60 м от его бараков, и база гибла
## в первой волне
const CAMP_START_MIN := 115.0
## Отступ лагеря от кромки карты при сдвиге, м
const CAMP_EDGE_PAD := 18.0
## Отступ центра хижины от кромки карты: полгабарита (2 м) + рисунок, м
const HUT_EDGE_PAD := 4.0

static func keep_camps_off_starts(hx: float, hz: float) -> int:
	var starts: Array = _CMap.objects_of(_CMap.data, "start")
	var moved: int = 0
	for c in _CMap.objects_of(_CMap.data, "camp"):
		var cp := Vector2(float(c["x"]), float(c["z"]))
		# Зажим у кромки — по ГАБАРИТУ лагеря (ТЗ 17.12.2026, map_bounds_strict):
		# иначе чистка размещения вернёт отодвинутый лагерь внутрь, к старту
		var x_lo: float = -hx + CAMP_EDGE_PAD
		var x_hi: float = hx - CAMP_EDGE_PAD
		var z_lo: float = -hz + CAMP_EDGE_PAD
		var z_hi: float = hz - CAMP_EDGE_PAD
		if _Opt.map_bounds_strict:
			var fr: Rect2 = _CMap.foot_rect(c, _CMap._is_main_camp(_CMap.data, c))
			x_lo = maxf(x_lo, -hx + _CMap.FOOT_EDGE_PAD - fr.position.x)
			x_hi = minf(x_hi, hx - _CMap.FOOT_EDGE_PAD - fr.end.x)
			z_lo = maxf(z_lo, -hz + _CMap.FOOT_EDGE_PAD - fr.position.y)
			z_hi = minf(z_hi, hz - _CMap.FOOT_EDGE_PAD - fr.end.y)
			if x_lo > x_hi or z_lo > z_hi:
				continue
		for _it in range(4):
			var near := Vector2.INF
			var nd: float = INF
			for so in starts:
				var sp := Vector2(float(so["x"]), float(so["z"]))
				var d: float = sp.distance_to(cp)
				if d < nd:
					nd = d
					near = sp
			if not near.is_finite() or nd >= CAMP_START_MIN - 0.5:
				break
			var dir: Vector2 = (cp - near).normalized() if nd > 0.1 else Vector2(0.0, -1.0)
			var np: Vector2 = near + dir * CAMP_START_MIN
			np.x = clampf(np.x, x_lo, x_hi)
			np.y = clampf(np.y, z_lo, z_hi)
			# Упёрлись в кромку — уходим вдоль неё дальше от старта
			if np.distance_to(near) < CAMP_START_MIN - 0.5:
				var side: float = signf(np.x - near.x) if (np.y <= z_lo + 0.1 or np.y >= z_hi - 0.1) else 0.0
				if side != 0.0:
					var need: float = sqrt(maxf(CAMP_START_MIN * CAMP_START_MIN - (np.y - near.y) * (np.y - near.y), 0.0))
					np.x = clampf(near.x + side * need, x_lo, x_hi)
			if np.distance_to(cp) < 0.5:
				break
			cp = np
		if cp.x != float(c["x"]) or cp.y != float(c["z"]):
			print("[КАРТА] лагерь орды (%.0f, %.0f) у старта — отодвинут в (%.0f, %.0f)" % [float(c["x"]), float(c["z"]), cp.x, cp.y])
			c["x"] = cp.x
			c["z"] = cp.y
			moved += 1
	return moved

## Низшая точка рельефа своей карты (решётка земли): под неё уходит чернота
## края мира (Main._build_world_edge, ТЗ 17.12.2026 — чёрное пятно у скал)
static var terrain_min_y: float = 0.0

static func build_terrain(main) -> void:
	# Загрузка сейва: деревня орды уже стоит там, где её поставили, — точку
	# лагеря (её читают штаб орды и поле дорог) не двигаем
	if GameManager.pending_load.is_empty():
		keep_camps_off_starts(float(main.MAP_HALF_X), float(main.MAP_HALF_Z))
		# Лагерь, отодвинутый от старта, мог лечь габаритом за кромку (ТЗ 17.12.2026)
		if _Opt.map_bounds_strict:
			_CMap.data["objects"] = _CMap.fit_objects(_CMap.data, true)
	zone_nodes.clear()
	mines.clear()
	flood = null
	invalidate()
	terrain_min_y = 0.0
	var hx: float = float(main.MAP_HALF_X)
	var hz: float = float(main.MAP_HALF_Z)
	var nx: int = int(ceil(2.0 * hx / LATTICE))
	var nz: int = int(ceil(2.0 * hz / LATTICE))
	var w: int = nx + 1
	var cnt: int = w * (nz + 1)
	var hs := PackedFloat32Array()
	hs.resize(cnt)
	var verts := PackedVector3Array()
	verts.resize(cnt)
	var cols := PackedColorArray()
	cols.resize(cnt)
	# Берег воды (ТЗ 15.12.2026, п. 3): x — гасит тайл стены на откосе воды,
	# y — мокрый песок у уреза (CustomMap.bank_at)
	var banks := PackedVector2Array()
	banks.resize(cnt)
	var gcols: int = _CMap.cols
	var grows: int = _CMap.rows
	var ground: PackedByteArray = _CMap.ground
	for j in range(nz + 1):
		var z: float = minf(-hz + float(j) * LATTICE, hz)
		for i in range(w):
			var x: float = minf(-hx + float(i) * LATTICE, hx)
			var h: float = main.get_terrain_height(x, z)
			var k: int = j * w + i
			hs[k] = h
			terrain_min_y = minf(terrain_min_y, h)
			verts[k] = Vector3(x, h, z)
			# Веса видов земли — по четырём клеткам вокруг точки решётки
			var r := 0.0
			var g := 0.0
			var b := 0.0
			var a := 0.0
			for o in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]:
				var cc: int = clampi(int(floor((x + o.x + hx) / _CMap.CELL)), 0, gcols - 1)
				var rr: int = clampi(int(floor((z + o.y + hz) / _CMap.CELL)), 0, grows - 1)
				var gk: int = int(ground[rr * gcols + cc])
				# Пойма на траве рисуется илистой — видно, какой участок заливает
				if gk == _CMap.G_GRASS and _CMap.zone[rr * gcols + cc] != 0:
					gk = _CMap.G_SCORCH
				# ── ДНО БРОДА — ПЕСОК (ТЗ 10.12.2026, п. 2) ─────────────────
				# Мель брода — полупрозрачное зеркало (MapFord, alpha 0.42)
				# поверх земли клетки, а земля там по умолчанию трава: переправа
				# читалась зелёной полосой поперёк реки. Песок под мелью (кроме
				# камня, нарисованного автором карты); веса по четырём клеткам
				# дают мягкую кромку косы на берегу, как у генерированного брода
				if _CMap.water[rr * gcols + cc] == _CMap.W_FORD and gk != _CMap.G_STONE:
					gk = _CMap.G_SAND
				match gk:
					_CMap.G_SAND: r += 0.25
					_CMap.G_SCORCH: g += 0.25
					_CMap.G_DARK: b += 0.25
					_CMap.G_STONE: a += 0.25
			cols[k] = Color(r, g, b, a)
			banks[k] = _CMap.bank_at(x, z)
	var norms := PackedVector3Array()
	norms.resize(cnt)
	for j in range(nz + 1):
		var j0: int = maxi(j - 1, 0)
		var j1: int = mini(j + 1, nz)
		for i in range(w):
			var i0: int = maxi(i - 1, 0)
			var i1: int = mini(i + 1, nx)
			var dhx: float = (hs[j * w + i1] - hs[j * w + i0]) / (float(i1 - i0) * LATTICE)
			var dhz: float = (hs[j1 * w + i] - hs[j0 * w + i]) / (float(j1 - j0) * LATTICE)
			norms[j * w + i] = Vector3(-dhx, 1.0, -dhz).normalized()
	var idx := PackedInt32Array()
	idx.resize(nx * nz * 6)
	var q := 0
	for j in range(nz):
		for i in range(nx):
			var a0: int = j * w + i
			idx[q] = a0
			idx[q + 1] = a0 + 1
			idx[q + 2] = a0 + w + 1
			idx[q + 3] = a0
			idx[q + 4] = a0 + w + 1
			idx[q + 5] = a0 + w
			q += 6
	var arrs: Array = []
	arrs.resize(Mesh.ARRAY_MAX)
	arrs[Mesh.ARRAY_VERTEX] = verts
	arrs[Mesh.ARRAY_NORMAL] = norms
	arrs[Mesh.ARRAY_COLOR] = cols
	arrs[Mesh.ARRAY_TEX_UV2] = banks
	arrs[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/cmap_ground.gdshader") as Shader
	var gt: Texture2D = _tex(String(main.TILE_COLOR_PATH) % int(main.GRASS_BASE_SHEET))
	var ft: Texture2D = _tex(String(main.TILE_FLAT_PATH))
	var et: Texture2D = _tex(String(main.TILE_ELEV_PATH))
	if gt == null:
		gt = ft
	mat.set_shader_parameter("grass_tex", gt)
	mat.set_shader_parameter("flat_tex", ft if ft != null else gt)
	mat.set_shader_parameter("elev_tex", et if et != null else gt)
	var px: int = int(main.TILE_PX)
	mat.set_shader_parameter("grass_rect", _rect(main.TILE_COLOR_LOW, int(main.COLOR_COLS), int(main.COLOR_ROWS), px))
	mat.set_shader_parameter("sand_rect", _rect(main.TILE_SAND, int(main.FLAT_COLS), int(main.FLAT_ROWS), px))
	mat.set_shader_parameter("stone_rect", _rect(main.TILE_ELEV_TOP, int(main.ELEV_COLS), int(main.ELEV_ROWS), px))
	mat.set_shader_parameter("wall_rect", _rect(main.TILE_ELEV_WALL, int(main.ELEV_COLS), int(main.ELEV_ROWS), px))
	mat.set_shader_parameter("grass_tint", main.GRASS_TINT)
	mat.set_shader_parameter("sand_tint", main.SAND_TINT)
	# Настроение карты (ТЗ 22.12.2026): "gloom" — тусклая сырая земля Main 3
	if String(_CMap.data.get("mood", "")) == "gloom":
		mat.set_shader_parameter("grass_tint", Color(0.40, 0.50, 0.42))
		mat.set_shader_parameter("dark_tint", Color(0.27, 0.36, 0.33))
		mat.set_shader_parameter("scorch_tint", Color(0.52, 0.36, 0.32))
		mat.set_shader_parameter("sand_tint", Color(0.66, 0.62, 0.56))
		mat.set_shader_parameter("rock_tint", Color(0.72, 0.70, 0.70))
	var mi := MeshInstance3D.new()
	mi.name = "Playfield"
	mi.mesh = mesh
	mi.material_override = mat
	main.add_child(mi)

# ═════════════════════════════════════════════════════════════════════════════
# ВОДА И ПРИРОДА
# ═════════════════════════════════════════════════════════════════════════════
## Меш зеркала по клеткам want (и кольцу соседей — урез режет буфер глубины)
## soft_edge (ТЗ 15.12.2026, п. 3): в COLOR.g — мягкая маска клеток want
## (размытие [1 2 1]²); шейдер отбрасывает зеркало ниже 0.48. Там,
## где край зеркала не режет земля (русло упирается в сухую пойму), он шёл
## лесенкой клеток; теперь — кривой. Где режет земля, маска лежит снаружи уреза
## mask_src (ТЗ 16.12.2026, п. 5-6) — клетки, по которым считается мягкая маска
## (по умолчанию want): пойме и броду даётся ОБЪЕДИНЕНИЕ с руслом, иначе два
## зеркала, скруглённые каждое по своей маске, оставляли между собой клин
## травы и щель («овал воды в разрыв реки»). excl — клетки соседа, чья маска
## кладётся в COLOR.b: шейдер поймы уступает руслу там, где рисует оно
static func _mirror_mesh(main, want: PackedByteArray, drop: float, soft_edge: bool = false,
		mask_src: PackedByteArray = PackedByteArray(), excl: PackedByteArray = PackedByteArray()) -> ArrayMesh:
	var cols: int = _CMap.cols
	var rows: int = _CMap.rows
	var cover := PackedFloat32Array()
	var cover_ex := PackedFloat32Array()
	var ring: int = 1
	if soft_edge:
		cover = _blur_mask(want if mask_src.is_empty() else mask_src, cols, rows)
		if not excl.is_empty():
			cover_ex = _blur_mask(excl, cols, rows)
		if not mask_src.is_empty():
			ring = 2
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads := 0
	var hx: float = float(main.MAP_HALF_X)
	var hz: float = float(main.MAP_HALF_Z)
	for r in range(rows):
		for c in range(cols):
			var hit := false
			for dr in range(-ring, ring + 1):
				for dc in range(-ring, ring + 1):
					var rr: int = r + dr
					var cc: int = c + dc
					if rr >= 0 and cc >= 0 and rr < rows and cc < cols and want[rr * cols + cc] != 0:
						hit = true
			if not hit:
				continue
			var x0: float = _CMap.ox + float(c) * _CMap.CELL
			var z0: float = _CMap.oz + float(r) * _CMap.CELL
			var x1: float = minf(x0 + _CMap.CELL, hx)
			var z1: float = minf(z0 + _CMap.CELL, hz)
			var pts: Array = [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z0), Vector2(x1, z1), Vector2(x0, z1)]
			for p in pts:
				var v: Vector2 = p
				var dp: float = _CMap.depth_at(v.x, v.y)
				var y: float = main.get_terrain_height(v.x, v.y) + dp - drop
				# глубина воды под зеркалом (0 — урез, 1 — метр и глубже): мель и пена у берега
				var cv: float = 1.0
				if soft_edge:
					# Без шума: маски соседних зеркал (русло и пойма) взаимно
					# дополняют друг друга, и шов между ними не даёт щели
					cv = clampf(_bil(cover, cols, rows, v.x, v.y), 0.0, 1.0)
				var ex: float = 0.0
				if not cover_ex.is_empty():
					ex = clampf(_bil(cover_ex, cols, rows, v.x, v.y), 0.0, 1.0)
				st.set_color(Color(clampf(dp - drop, 0.0, 1.0), cv, ex, 1.0))
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(v.x, y, v.y))
			quads += 1
	if quads == 0:
		return null
	return st.commit()

static func _blur_mask(want: PackedByteArray, cols: int, rows: int) -> PackedFloat32Array:
	var n: int = cols * rows
	var a := PackedFloat32Array()
	a.resize(n)
	for i in range(n):
		a[i] = 1.0 if want[i] != 0 else 0.0
	var b := PackedFloat32Array()
	b.resize(n)
	for _pass in range(2):
		for r in range(rows):
			var row: int = r * cols
			for c in range(cols):
				b[row + c] = (a[row + maxi(c - 1, 0)] + 2.0 * a[row + c] + a[row + mini(c + 1, cols - 1)]) * 0.25
		for r2 in range(rows):
			var up: int = maxi(r2 - 1, 0) * cols
			var dn: int = mini(r2 + 1, rows - 1) * cols
			var row2: int = r2 * cols
			for c2 in range(cols):
				a[row2 + c2] = (b[up + c2] + 2.0 * b[row2 + c2] + b[dn + c2]) * 0.25
	return a

## Билинейная выборка поля клеток в мировой точке
static func _bil(f: PackedFloat32Array, cols: int, rows: int, x: float, z: float) -> float:
	var fx: float = (x - _CMap.ox) / _CMap.CELL - 0.5
	var fz: float = (z - _CMap.oz) / _CMap.CELL - 0.5
	var c0: int = int(floor(fx))
	var r0: int = int(floor(fz))
	var tx: float = fx - float(c0)
	var tz: float = fz - float(r0)
	var c1: int = clampi(c0 + 1, 0, cols - 1)
	var r1: int = clampi(r0 + 1, 0, rows - 1)
	c0 = clampi(c0, 0, cols - 1)
	r0 = clampi(r0, 0, rows - 1)
	var a: float = f[r0 * cols + c0]
	var b: float = f[r0 * cols + c1]
	var c: float = f[r1 * cols + c0]
	var d: float = f[r1 * cols + c1]
	return (a + (b - a) * tx) * (1.0 - tz) + (c + (d - c) * tx) * tz

static func _water_mat(main, shallow: bool, tint: Color, alpha: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/cmap_shallow.gdshader" if shallow else "res://shaders/cmap_water.gdshader") as Shader
	var tex: Texture2D = _tex(String(main.TILE_WATER_PATH))
	m.set_shader_parameter("has_tex", 1.0 if tex != null else 0.0)
	if tex != null:
		m.set_shader_parameter("water_tex", tex)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("ripple", float(clampi(_Opt.water_ripple, 0, 2)))
	if shallow:
		m.set_shader_parameter("alpha", alpha)
	return m

static func build_world(main) -> void:
	var world: Node3D = main.world_root()
	var n: int = _CMap.cols * _CMap.rows
	# ── зеркала: глубокая вода, мель брода, поймы ────────────────────────────
	var deep := PackedByteArray()
	deep.resize(n)
	var ford := PackedByteArray()
	ford.resize(n)
	var zone_cells: Array = [0, 0, 0, 0, 0]
	for i in range(n):
		var z: int = _CMap.zone[i]
		if z > 0 and z <= _CMap.ZONE_MAX:
			zone_cells[z] += 1
		elif _CMap.water[i] == _CMap.W_DEEP:
			deep[i] = 1
		elif _CMap.water[i] == _CMap.W_FORD:
			ford[i] = 1
	# Русло: в COLOR.b — маска «русло ∪ поймы»: по ней светлеет кромка (к броду
	# и берегу), а на стыке с поймой кромки нет — шва не видно
	var all_deep := PackedByteArray()
	all_deep.resize(n)
	for i6 in range(n):
		all_deep[i6] = 1 if (deep[i6] != 0 or (_CMap.zone[i6] > 0 and _CMap.zone[i6] <= _CMap.ZONE_MAX)) else 0
	var dm: ArrayMesh = _mirror_mesh(main, deep, MIRROR_DROP, true, PackedByteArray(), all_deep)
	if dm != null:
		var mi := MeshInstance3D.new()
		mi.name = "MapWater"
		mi.mesh = dm
		mi.material_override = _water_mat(main, false, Color(0.74, 0.88, 1.0), 1.0)
		world.add_child(mi)
	# Мель брода: маска — брод ∪ русло (к глубокой воде мель сплошная, к песку
	# берега тает по кривой, а не обрывается клетками)
	var ford_src := PackedByteArray()
	ford_src.resize(n)
	for i4 in range(n):
		ford_src[i4] = 1 if (ford[i4] != 0 or deep[i4] != 0) else 0
	var fm: ArrayMesh = _mirror_mesh(main, ford, FORD_MIRROR_DROP, true, ford_src, deep)
	if fm != null:
		var fi := MeshInstance3D.new()
		fi.name = "MapFord"
		fi.mesh = fm
		# Мель над песком (ТЗ 10.12.2026, п. 2): прозрачнее и голубее прежней
		# (0.80, 1.0, 0.92) × 0.42 — та на песке давала болотный оттенок
		fi.material_override = _water_mat(main, true, Color(0.80, 0.94, 1.0), 0.34)
		world.add_child(fi)
	for zi in range(1, _CMap.ZONE_MAX + 1):
		if int(zone_cells[zi]) == 0:
			continue
		var zb := PackedByteArray()
		zb.resize(n)
		for i2 in range(n):
			if _CMap.zone[i2] == zi:
				zb[i2] = 1
		var zsrc := PackedByteArray()
		zsrc.resize(n)
		for i5 in range(n):
			zsrc[i5] = 1 if (zb[i5] != 0 or deep[i5] != 0) else 0
		var zm: ArrayMesh = _mirror_mesh(main, zb, MIRROR_DROP, true, zsrc, deep)
		if zm == null:
			continue
		var zn := MeshInstance3D.new()
		zn.name = "MapZone%d" % zi
		zn.mesh = zm
		zn.material_override = _water_mat(main, false, Color(0.74, 0.88, 1.0), 1.0)
		(zn.material_override as ShaderMaterial).set_shader_parameter("yield_b", 1.0)
		world.add_child(zn)
		var wet_now: bool = bool(_CMap.zone_flooded[zi])
		zn.position.y = 0.0 if wet_now else -(_CMap.ZONE_BED + 0.2)
		zn.visible = wet_now
		zone_nodes[zi] = zn
	# ── природа ─────────────────────────────────────────────────────────────
	var bushes: Array = main._bush_textures()
	var planted := 0
	for o in _CMap.data.get("objects", []):
		var d: Dictionary = o
		var x: float = float(d.get("x", 0.0))
		var z: float = float(d.get("z", 0.0))
		if absf(x) > float(main.MAP_HALF_X) - 1.0 or absf(z) > float(main.MAP_HALF_Z) - 1.0:
			continue
		match String(d.get("t", "")):
			"tree":
				var tree := ResourceNode.new()
				tree.resource_type = Constants.RESOURCE_WOOD
				tree.remaining = randf_range(480.0, 720.0) * float(main.TREE_WOOD_MULT)
				var tk: int = int(d.get("k", 0))
				tree.tree_variant = tk if tk >= 1 and tk <= 4 else randi_range(1, 4)
				tree.forest_kind = clampi(int(d.get("f", 0)), 0, 2)
				tree.tree_scale = clampf(float(d.get("s", 1.0)), 0.5, 2.0)
				# Старая карта: дерево ровно в центре клетки (кисть в 1 клетку с
				# привязкой) сходит с решётки тем же сдвигом, что даёт редактор
				# (ТЗ 17.12.2026, editor_tree_jitter); из клетки 2 м не выходит
				if _Opt.editor_tree_jitter and absf(fposmod(x - _CMap.ox, _CMap.CELL) - 1.0) < 0.02 \
						and absf(fposmod(z - _CMap.oz, _CMap.CELL) - 1.0) < 0.02:
					var jt: Vector2 = _CMap.tree_jitter(x, z)
					x += jt.x
					z += jt.y
				world.add_child(tree)
				tree.global_position = Vector3(x, main.get_terrain_height(x, z), z)
				planted += 1
			"bush":
				if bushes.is_empty() or GameManager.veg == null:
					continue
				var bk: int = int(d.get("k", 0))
				var btex: Texture2D = bushes[(bk - 1) % bushes.size()] if bk >= 1 else bushes[randi() % bushes.size()]
				var sc: float = 2.9 * clampf(float(d.get("s", 1.0)), 0.4, 2.5)
				GameManager.veg.plant(btex, Vector3(x, _veg_y(main, x, z), z), sc / maxf(_BB.frame_aspect(btex), 0.01), world)
			"deco":
				var k: int = clampi(int(d.get("k", 1)), 1, 18)
				var dtex: Texture2D = main._deco_tex(k)
				if dtex == null or GameManager.veg == null:
					continue
				var h: float = 0.85
				if k >= 16 and k <= 17:
					h = float(main.DECO_SIGN_H)
				elif k == 18:
					h = float(main.DECO_CROW_H)
				GameManager.veg.plant(dtex, Vector3(x, _veg_y(main, x, z), z), h * clampf(float(d.get("s", 1.0)), 0.4, 2.5), world)
	var props: Array = _CMap.objects_of(_CMap.data, "prop")
	if _Opt.fort_props and not props.is_empty():
		var fp = load("res://scripts/fort/FortProps.gd").new()
		world.add_child(fp)
		fp.build(main, props)
	print("[КАРТА] деревьев %d, клеток воды %d" % [planted, deep.count(1)])

## Основание декора: по рельефу, если автор поднимал землю; иначе y = 0, как
## сажает генератор (вид кустов тот же, что на обычной карте)
static func _veg_y(main, x: float, z: float) -> float:
	if preload("res://scripts/perf_config.gd").deco_on_ground and main != null:
		return float(main.get_terrain_height(x, z))
	var e: float = _CMap.elev_at(x, z)
	return e if absf(e) > 0.3 else 0.0

# ═════════════════════════════════════════════════════════════════════════════
# СТАРТ ПАРТИИ
# ═════════════════════════════════════════════════════════════════════════════
static func spawn_resources(main) -> void:
	for o in _CMap.objects_of(_CMap.data, "ore"):
		var res: int = Constants.RESOURCE_GOLD if String(o.get("res", "gold")) == "gold" else Constants.RESOURCE_STONE
		main._spawn_resource_cluster(Vector3(float(o["x"]), 0.0, float(o["z"])), res, true)

static func _land(main, x: float, z: float) -> Vector3:
	var q: Vector2 = _CMap.nearest_dry(x, z)
	if q.is_finite():
		x = q.x
		z = q.y
	return Vector3(x, main.get_terrain_height(x, z), z)

static func spawn_objects(main) -> void:
	var world: Node3D = main.world_root()
	var horde: bool = _Opt.goblin_village and has_camp()
	# ── лагерь орды: главная хата, хижины, вожак (как у генератора) ─────────
	if horde:
		main._spawn_goblin_village()
		var camps: Array = _CMap.objects_of(_CMap.data, "camp")
		for ci in range(1, camps.size()):
			# Малые лагеря: три хижины (еда орды) вокруг точки
			var cp: Vector3 = _land(main, float(camps[ci]["x"]), float(camps[ci]["z"]))
			for hk in range(3):
				var ang: float = TAU * float(hk) / 3.0
				var hp: Vector3 = _land(main, cp.x + cos(ang) * 6.0, cp.z + sin(ang) * 6.0)
				# Хижина целиком в полотне карты (ТЗ 17.12.2026, map_bounds_strict)
				if _Opt.map_bounds_strict:
					hp = _land(main, clampf(hp.x, -float(main.MAP_HALF_X) + HUT_EDGE_PAD, float(main.MAP_HALF_X) - HUT_EDGE_PAD),
						clampf(hp.z, -float(main.MAP_HALF_Z) + HUT_EDGE_PAD, float(main.MAP_HALF_Z) - HUT_EDGE_PAD))
				var hut: Building = load("res://scripts/goblin/GoblinHut.gd").new()
				hut.faction = Constants.FACTION_GOBLIN
				world.add_child(hut)
				hut.global_position = hp
	# ── рудники ──────────────────────────────────────────────────────────────
	for o in _CMap.objects_of(_CMap.data, "mine"):
		var mp: Vector3 = _land(main, float(o["x"]), float(o["z"]))
		main._clear_area_of_resources(mp, float(main.GOLD_MINE_CLEAR))
		var m := Mine.new()
		m.faction = Constants.FACTION_NEUTRAL
		world.add_child(m)
		m.global_position = mp
		mines.append(m)
		var own: int = int(o.get("own", -1))
		if own == Constants.FACTION_GOBLIN and horde:
			m.set_owner_faction(Constants.FACTION_GOBLIN)
			if GameManager.goblin_mine == null or not is_instance_valid(GameManager.goblin_mine):
				GameManager.goblin_mine = m
				main._spawn_mine_guard(m, _Spawn.CAMP_MINE_GUARD)
				if main.goblin_ai != null:
					main.goblin_ai.attach_mine(m)
			else:
				main._spawn_mine_guard(m, _Spawn.TERRITORY_MINE_GUARD)
		elif bool(o.get("guard", false)) and horde:
			main.territory_guard_squads += int(main._spawn_mine_guard(m, _Spawn.TERRITORY_MINE_GUARD))
	# ── ЦИТАДЕЛИ (ТЗ 22.12.2026) ─────────────────────────────────────────────
	if _Opt.citadel_on:
		for oc in _CMap.objects_of(_CMap.data, "citadel"):
			var cpos := Vector3(float(oc["x"]), 0.0, float(oc["z"]))
			cpos.y = main.get_terrain_height(cpos.x, cpos.z)
			var ct = load("res://scripts/fort/Citadel.gd").new()
			ct.faction = Constants.FACTION_NEUTRAL
			world.add_child(ct)
			ct.global_position = cpos
			mines.append(ct)
			if bool(oc.get("guard", true)) and horde:
				_citadel_guard(main, ct)
	# ── логова троллей ───────────────────────────────────────────────────────
	if _Opt.goblin_village:
		var lair_script = load("res://scripts/goblin/TrollLair.gd")
		for o2 in _CMap.objects_of(_CMap.data, "lair"):
			var c: Vector3 = _land(main, float(o2["x"]), float(o2["z"]))
			var lair: Building = lair_script.new()
			lair.faction = Constants.FACTION_GOBLIN
			world.add_child(lair)
			lair.global_position = c
			var sf: int = Constants.FACTION_GOBLIN
			var dp: float = c.distance_to(main.PLAYER_BASE_ANCHOR)
			var de: float = c.distance_to(main.ENEMY_BASE_ANCHOR)
			if dp < 140.0 and dp <= de:
				sf = Constants.FACTION_PLAYER
			elif de < 140.0 and bool(main.red_in_match()):
				sf = Constants.FACTION_ENEMY
			lair.set("side_faction", sf)
			GameManager.register_lair(lair)
			if not GameManager.lair_spots.has(sf):
				GameManager.lair_spots[sf] = c
			if GameManager.troll_lair == null or not is_instance_valid(GameManager.troll_lair):
				GameManager.troll_lair = lair
			lair.call("spawn_guards", _GobCfg.LAIR_START_TROLLS * int(lair_script.guard_mult()))
			main._dress_lair_glade(c)
	# ── постройки сторон ─────────────────────────────────────────────────────
	var sl = load("res://scripts/SaveLoadManager.gd")
	for o3 in _CMap.objects_of(_CMap.data, "bld"):
		var f: int = slot_faction(int(o3.get("slot", 0)))
		if not side_in_match(main, f):
			continue
		var b: Building = sl._make_building(String(o3.get("id", "")))
		if b == null:
			continue
		b.faction = f
		world.add_child(b)
		b.global_position = _land(main, float(o3["x"]), float(o3["z"]))
		if f == Constants.FACTION_PLAYER and b is Castle:
			main._castle_placed = true
	# ── отряды сторон ────────────────────────────────────────────────────────
	for o4 in _CMap.objects_of(_CMap.data, "squad"):
		var f2: int = slot_faction(int(o4.get("slot", 0)))
		if not side_in_match(main, f2):
			continue
		var uid: String = String(o4.get("unit", "spearman"))
		# Род войск из чужого файла: неизвестный — отряд не рождается (не вызов у null)
		if not Building.PRELOAD_SCENES.has(uid):
			continue
		var cnt: int = clampi(int(o4.get("n", 30)), 1, 120)
		var at: Vector3 = _land(main, float(o4["x"]), float(o4["z"]))
		var vet: int = clampi(int(o4.get("vet", 0)), 0, 7)
		if f2 == Constants.FACTION_GOBLIN:
			var gs: int = main.spawn_goblin_squad(uid, cnt, at, false, 0, false)
			if gs > 0 and vet > 0:
				main.grant_squad_veterancy(gs, vet, 0, [])
		else:
			main._spawn_start_squads(f2, [{"unit": uid, "count": cnt, "vet": vet, "picks": 0}], at, [])

## Охрана цитадели — на её же ярусе, перед фасадом и с боков: общее кольцо
## рудника (Main._spawn_mine_guard) легло бы под гору
static func _citadel_guard(main, ct) -> void:
	var c: Vector3 = ct.global_position
	var made := 0
	for i in range(_Spawn.CITADEL_GUARD.size()):
		var row: Dictionary = _Spawn.CITADEL_GUARD[i]
		var off: Vector2 = row["at"]
		var at: Vector3 = _land(main, c.x + off.x, c.z + off.y)
		var sid: int = main.spawn_goblin_squad(String(row["unit"]), int(row["count"]), at, false, 0, false)
		if sid <= 0:
			continue
		made += 1
		if int(row.get("vet", 0)) > 0:
			main.grant_squad_veterancy(sid, int(row["vet"]), 0, [])
		if main.goblin_ai != null:
			main.goblin_ai.register_mine_guard(sid, ct, at)
	if made > 0:
		ct.set_owner_faction(Constants.FACTION_GOBLIN)
	print("[КРЕПОСТЬ] цитадель: охраны отрядов %d" % made)

static func start_flood(main) -> void:
	var has_zone := false
	for zi in range(1, _CMap.ZONE_MAX + 1):
		if zone_nodes.has(zi):
			has_zone = true
	if not has_zone:
		return
	flood = load("res://scripts/map/FloodControl.gd").new()
	flood.name = "FloodControl"
	main.add_child(flood)
	flood.setup(main)

# ═════════════════════════════════════════════════════════════════════════════
# ШАГ У ВОДЫ
# ═════════════════════════════════════════════════════════════════════════════
## Разрешённый шаг вдоль берега водоёма любой формы (Main.slide_around_water)
static func slide(from: Vector3, step: Vector3) -> Vector3:
	var len: float = step.length()
	if _CMap.wet_at(from.x, from.z):
		var shore: Vector2 = _CMap.nearest_dry(from.x, from.z)
		if not shore.is_finite():
			return step
		var out := Vector3(shore.x - from.x, 0.0, shore.y - from.z)
		return out.normalized() * len if out.length() > 1e-4 else step
	if not _CMap.wet_at(from.x + step.x, from.z + step.z):
		return step
	if len < 1e-6:
		return Vector3.ZERO
	for a in [0.6, -0.6, 1.2, -1.2, 1.75, -1.75]:
		var d: Vector3 = step.rotated(Vector3.UP, float(a))
		if not _CMap.wet_at(from.x + d.x, from.z + d.z):
			return d
	return Vector3.ZERO

# ═════════════════════════════════════════════════════════════════════════════
# ДОРОГИ ОРДЫ: ПОЛЕ РАССТОЯНИЙ ОТ ЛАГЕРЯ
# ═════════════════════════════════════════════════════════════════════════════
## Сбросить поле и ключевую точку (новая карта, затопление/осушение поймы)
static var field_core_calls: int = 0     # стендам

static func invalidate() -> void:
	_field_ok = false
	_key_ok = false

static func _steep(i: int) -> bool:
	var cols: int = _CMap.cols
	var c: int = i % cols
	var e: float = _CMap.elev[i]
	if c > 0 and absf(_CMap.elev[i - 1] - e) > STEEP_DH:
		return true
	if c < cols - 1 and absf(_CMap.elev[i + 1] - e) > STEEP_DH:
		return true
	if i >= cols and absf(_CMap.elev[i - cols] - e) > STEEP_DH:
		return true
	if i + cols < _CMap.elev.size() and absf(_CMap.elev[i + cols] - e) > STEEP_DH:
		return true
	return false

## Ближайшая проходимая клетка к точке в пределах rad клеток; −1 — нет
static func _free_cell(solid: PackedByteArray, x: float, z: float, rad: int = 4) -> int:
	var cols: int = _CMap.cols
	var rows: int = _CMap.rows
	var c: int = clampi(int(floor((x - _CMap.ox) / _CMap.CELL)), 0, cols - 1)
	var r: int = clampi(int(floor((z - _CMap.oz) / _CMap.CELL)), 0, rows - 1)
	if solid[r * cols + c] == 0:
		return r * cols + c
	var best := -1
	var bd := 1 << 30
	for dr in range(-rad, rad + 1):
		for dc in range(-rad, rad + 1):
			var rr: int = r + dr
			var cc: int = c + dc
			if rr < 0 or cc < 0 or rr >= rows or cc >= cols or solid[rr * cols + cc] != 0:
				continue
			var d: int = dr * dr + dc * dc
			if d < bd:
				bd = d
				best = rr * cols + cc
	return best

static var _solid: PackedByteArray = PackedByteArray()

static func _ensure_field(main) -> void:
	if _field_ok:
		return
	_field_ok = true
	var cols: int = _CMap.cols
	var rows: int = _CMap.rows
	var n: int = cols * rows
	var in_core: bool = _Opt.map_field_core and GameManager.army != null
	if in_core:
		_solid = GameManager.army.cm_solid(_CMap.wet, _CMap.block, _CMap.elev, cols, rows, STEEP_DH)
	else:
		_solid.resize(n)
		for i in range(n):
			_solid[i] = 1 if (_CMap.solid_cell(i) or _steep(i)) else 0
	_field.resize(n)
	_field.fill(-1)
	# Источник — лагерь орды; нет лагеря — база красного (его дороги те же)
	var src: Vector3 = camp_point(main) if has_camp() else main.ENEMY_BASE_ANCHOR
	_field_src = _free_cell(_solid, src.x, src.z, 8)
	if _field_src < 0:
		return
	# Волна в ширину — в ядре (ручка map_field_core): 39 тыс. клеток в GDScript — рывок 150-190 мс
	if in_core:
		_field = GameManager.army.cm_field(_solid, cols, rows, _field_src)
		field_core_calls += 1
		return
	var queue := PackedInt32Array()
	queue.resize(n)
	var head := 0
	var tail := 0
	queue[tail] = _field_src
	tail += 1
	_field[_field_src] = 0
	while head < tail:
		var cur: int = queue[head]
		head += 1
		var cc: int = cur % cols
		var cr: int = cur / cols
		var d: int = _field[cur] + 1
		for dr in range(-1, 2):
			var rr: int = cr + dr
			if rr < 0 or rr >= rows:
				continue
			for dc in range(-1, 2):
				if dr == 0 and dc == 0:
					continue
				var c2: int = cc + dc
				if c2 < 0 or c2 >= cols:
					continue
				var j: int = rr * cols + c2
				if _field[j] >= 0 or _solid[j] != 0:
					continue
				# Угол не срезается: по диагонали — только мимо свободных клеток
				if dr != 0 and dc != 0 and (_solid[cr * cols + c2] != 0 or _solid[rr * cols + cc] != 0):
					continue
				_field[j] = d
				queue[tail] = j
				tail += 1

## Есть ли дорога от лагеря орды к точке (по клеткам карты: вода, скалы, обрывы)
static func reachable(main, p: Vector3) -> bool:
	_ensure_field(main)
	if _field_src < 0:
		return true
	var c: int = _free_cell(_solid, p.x, p.z, 5)
	# Цель в воде/скале (постройка у кромки) — смотрим клетки вокруг неё
	if c >= 0 and _field[c] >= 0:
		return true
	var cols: int = _CMap.cols
	var cc: int = clampi(int(floor((p.x - _CMap.ox) / _CMap.CELL)), 0, cols - 1)
	var cr: int = clampi(int(floor((p.z - _CMap.oz) / _CMap.CELL)), 0, _CMap.rows - 1)
	for dr in range(-5, 6):
		for dc in range(-5, 6):
			var rr: int = cr + dr
			var c2: int = cc + dc
			if rr >= 0 and c2 >= 0 and rr < _CMap.rows and c2 < cols and _field[rr * cols + c2] >= 0:
				return true
	return false

## Клетки дороги от точки к лагерю (спуск по полю); пусто — дороги нет
static func _path_cells(main, from: Vector3) -> PackedInt32Array:
	_ensure_field(main)
	var out := PackedInt32Array()
	if _field_src < 0:
		return out
	var cur: int = _free_cell(_solid, from.x, from.z, 6)
	if cur < 0 or _field[cur] < 0:
		return out
	var cols: int = _CMap.cols
	var rows: int = _CMap.rows
	out.append(cur)
	while _field[cur] > 0:
		var best := -1
		var bd: int = _field[cur]
		var cc: int = cur % cols
		var cr: int = cur / cols
		for dr in range(-1, 2):
			for dc in range(-1, 2):
				var rr: int = cr + dr
				var c2: int = cc + dc
				if rr < 0 or c2 < 0 or rr >= rows or c2 >= cols:
					continue
				var j: int = rr * cols + c2
				if _field[j] < 0 or _field[j] >= bd:
					continue
				if dr != 0 and dc != 0 and (_solid[cr * cols + c2] != 0 or _solid[rr * cols + cc] != 0):
					continue
				bd = _field[j]
				best = j
		if best < 0:
			break
		cur = best
		out.append(cur)
	return out

## «Брод» своей карты — точка, за которую дерутся: переправа (клетка мели) на
## дороге лагерь орды → база игрока; нет мели на дороге — середина дороги; нет
## дороги — ближайший к середине отрезка брод или сама середина (на сухом)
static func key_point(main) -> Vector3:
	if _key_ok:
		return _key
	_key_ok = true
	var a: Vector3 = main.PLAYER_BASE_ANCHOR
	var path: PackedInt32Array = _path_cells(main, a)
	var fords: Array = _CMap.ford_centres()
	_key = Vector3.INF
	if path.size() >= 2:
		var hit := -1
		for k in range(path.size()):
			if _CMap.water[path[k]] == _CMap.W_FORD:
				hit = path[k]
				break
		var p: Vector3 = _CMap.cell_centre(hit if hit >= 0 else path[path.size() / 2])
		if hit >= 0:
			var bd := INF
			for f in fords:
				var d: float = (f as Vector3).distance_to(p)
				if d < bd:
					bd = d
					_key = f
		if not _key.is_finite():
			_key = p
	else:
		var src: Vector3 = camp_point(main) if has_camp() else main.ENEMY_BASE_ANCHOR
		var mid: Vector3 = (a + src) * 0.5
		var bd2 := INF
		for f2 in fords:
			# Залитый брод (пойма под водой) — не переправа
			if _CMap.wet_at((f2 as Vector3).x, (f2 as Vector3).z):
				continue
			var d2: float = (f2 as Vector3).distance_to(mid)
			if d2 < bd2:
				bd2 = d2
				_key = f2
		if not _key.is_finite():
			# Дороги нет и брода нет: рубеж — самая близкая к базе игрока
			# клетка, до которой орда доходит (встаёт у преграды, а не в ней)
			var best := -1
			var bq := INF
			for i in range(_field.size()):
				if _field[i] < 0:
					continue
				var cp: Vector3 = _CMap.cell_centre(i)
				var dq: float = (cp.x - a.x) * (cp.x - a.x) + (cp.z - a.z) * (cp.z - a.z)
				if dq < bq:
					bq = dq
					best = i
			if best >= 0:
				_key = _CMap.cell_centre(best)
			else:
				var q: Vector2 = _CMap.nearest_dry(mid.x, mid.z)
				_key = Vector3(q.x, 0.0, q.y) if q.is_finite() else Vector3(mid.x, 0.0, mid.z)
	_key.y = 0.0
	print("[КАРТА] ключевая точка орды/ИИ: ", Vector2(_key.x, _key.z).round(),
		" (бродов %d, дорога к базе игрока %s)" % [fords.size(), "есть" if path.size() >= 2 else "НЕТ"])
	return _key

## Точки маршрута лагерь → цель (без старта, с концом); пусто — дороги нет
static func route(main, to: Vector3) -> Array:
	var cells: PackedInt32Array = _path_cells(main, to)
	var out: Array = []
	if cells.size() < 2:
		return out
	var k: int = cells.size() - 1 - ROUTE_STEP_CELLS
	while k > ROUTE_STEP_CELLS / 2:
		out.append(_CMap.cell_centre(cells[k]))
		k -= ROUTE_STEP_CELLS
	out.append(_CMap.cell_centre(cells[0]))
	return out

## Точка входа волны: ближайшая к цели точка входа карты, откуда есть дорога к
## лагерю (и по правилам Main._entry_ok). INF — точек входа нет/не годятся:
## тогда Main ищет по кромке карты, с той же проверкой дороги
static func horde_entry(main, goal: Vector3) -> Vector3:
	var entries: Array = _CMap.objects_of(_CMap.data, "entry")
	if entries.is_empty():
		return Vector3.INF
	for strict in [true, false]:
		var best := Vector3.INF
		var bd := INF
		for e in entries:
			var p := Vector2(float(e["x"]), float(e["z"]))
			if not bool(main._entry_ok(p, 0, strict)):
				continue
			var d: float = Vector2(goal.x, goal.z).distance_to(p)
			if d < bd:
				bd = d
				best = Vector3(p.x, main.get_terrain_height(p.x, p.y), p.y)
		if best.is_finite():
			return best
	return Vector3.INF
