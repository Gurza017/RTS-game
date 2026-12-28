extends Node3D
## ═════════════════════════════════════════════════════════════════════════════
## РАССТАНОВКА КРЕПОСТИ НА КАРТЕ (ТЗ 22.12.2026, ручка perf_config.fort_props)
## ═════════════════════════════════════════════════════════════════════════════
## Стоячие предметы рисует общий слой растительности (один вызов на картинку),
## плоские (плиты, ступени) — по одному мешу на картинку, вершины лежат на
## рельефе. Стены непроходимы: их круги одной записью уходят в реестр
## фундаментов ядра (тот же, что у зданий) — шаг скользит вдоль, A* обходит.
## Ручка building_obstacles («сквозь здания ходят») стен не касается:
## GameManager.fort_solid. Узел снят (новая партия) — запись снята.
const _Art := preload("res://scripts/fort/FortArt.gd")
const FLAT_LIFT := 0.05
const FLAT_STEP := 1.0

var placed: int = 0
var circles: PackedFloat32Array = PackedFloat32Array()

func build(main, objs: Array) -> void:
	name = "FortProps"
	var flats: Dictionary = {}
	for o in objs:
		var d: Dictionary = o
		var id: String = String(d.get("id", ""))
		var tex: Texture2D = _Art.tex(id)
		if tex == null:
			continue
		var x: float = float(d["x"])
		var z: float = float(d["z"])
		var s: float = clampf(float(d.get("s", 1.0)), 0.4, 2.5)
		if _Art.is_flat(id):
			if not flats.has(id):
				flats[id] = []
			(flats[id] as Array).append(d)
			placed += 1
			continue
		if GameManager.veg != null:
			var slot = GameManager.veg.plant(tex, Vector3(x, main.get_terrain_height(x, z), z),
				_Art.size_of(id, s).y, main.world_root(), 0.0, 0.0, int(d.get("m", 0)) != 0)
			# Глубина — у подошвы: стена не перекрывает бойца перед собой
			if slot != null and slot.bucket != null and slot.bucket.mat != null:
				slot.bucket.mat.set_shader_parameter("base_drop", 0.5)
		_Art.circles(id, x, z, s, circles)
		placed += 1
	for id2 in flats:
		_build_flat(main, String(id2), flats[id2])
	if not circles.is_empty():
		GameManager.fort_solid = true
		GameManager.register_building_obstacle(get_instance_id(), circles)
	print("[КРЕПОСТЬ] предметов %d, непроходимых кругов %d" % [placed, circles.size() / 3])

func _exit_tree() -> void:
	if not circles.is_empty():
		GameManager.unregister_building_obstacle(get_instance_id())
		GameManager.fort_solid = false

func _build_flat(main, id: String, list: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for o in list:
		var d: Dictionary = o
		var sz: Vector2 = _Art.size_of(id, clampf(float(d.get("s", 1.0)), 0.4, 2.5))
		var nx: int = maxi(int(ceil(sz.x / FLAT_STEP)), 1)
		var nz: int = maxi(int(ceil(sz.y / FLAT_STEP)), 1)
		var a: float = float(int(d.get("r", 0)) % 4) * PI * 0.5
		var ca: float = cos(a)
		var sa: float = sin(a)
		for j in range(nz + 1):
			for i in range(nx + 1):
				var u: float = float(i) / float(nx)
				var v: float = float(j) / float(nz)
				var lx: float = (u - 0.5) * sz.x
				var lz: float = (v - 0.5) * sz.y
				var px: float = float(d["x"]) + lx * ca - lz * sa
				var pz: float = float(d["z"]) + lx * sa + lz * ca
				st.set_uv(Vector2(1.0 - u if int(d.get("m", 0)) != 0 else u, v))
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(px, main.get_terrain_height(px, pz) + FLAT_LIFT, pz))
		for j2 in range(nz):
			for i2 in range(nx):
				var q: int = base + j2 * (nx + 1) + i2
				for k in [q, q + 1, q + nx + 2, q, q + nx + 2, q + nx + 1]:
					st.add_index(k)
		base += (nx + 1) * (nz + 1)
	var mi := MeshInstance3D.new()
	mi.name = "Flat_" + id
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.albedo_texture = _Art.tex(id)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.9
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
