extends MeshInstance3D

## ═══════════════════════════════════════════════════════════════════════════
## ОТЛАДОЧНАЯ ОТРИСОВКА ЛЕНТЫ ФРОНТА (проект 27.11.2026, этап 1)
## ═══════════════════════════════════════════════════════════════════════════
## Рисует то, что посчитало ядро (ArmyCore.FrontPass): линию фронта отряда
## (точка F, полуширина, стрелка нормали «от нас к врагу») и ромб под каждым
## бойцом в ленте — жёлтый УДАР, оранжевый ПОДПОР, зелёный РЕЗЕРВ. Линия
## фронта: синяя — игрок, красная — противник, зелёная — орда; белая точка —
## отряд в окружении (фронта нет, весь отряд — удар).
## Перестраивается только при новом расчёте (4 раза в секунду), один
## ImmediateMesh на всё. Включается F6 в партии (ручка front_band_debug)

const _Opt := preload("res://scripts/perf_config.gd")
const LIFT := 0.12          # над землёй, м
const DOT := 0.22           # полуразмер ромба, м
const BAND_COL := [Color(1, 1, 1, 0.0), Color(1.0, 0.92, 0.1), Color(1.0, 0.55, 0.1), Color(0.2, 0.95, 0.3)]
const SIDE_COL := [Color(0.3, 0.6, 1.0), Color(1.0, 0.25, 0.2), Color(0.4, 1.0, 0.4), Color(1, 1, 1)]

var _im := ImmediateMesh.new()
var _seen: int = -1
var lines_drawn: int = 0     # стенду: отрезков в последней перестройке

func _ready() -> void:
	mesh = _im
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = true
	m.render_priority = 100
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(_dt: float) -> void:
	if not _Opt.front_band_debug:
		if visible:
			visible = false
			_im.clear_surfaces()
			_seen = -1
		return
	visible = true
	if GameManager.front_passes == _seen:
		return
	_seen = GameManager.front_passes
	rebuild()

func _seg(a: Vector3, b: Vector3, c: Color) -> void:
	_im.surface_set_color(c); _im.surface_add_vertex(a)
	_im.surface_set_color(c); _im.surface_add_vertex(b)
	lines_drawn += 1

func rebuild() -> void:
	_im.clear_surfaces()
	lines_drawn = 0
	var recs: PackedFloat32Array = GameManager.front_recs
	var rows: PackedFloat32Array = GameManager.army.front_rows()
	if recs.is_empty() and rows.is_empty():
		return
	_im.surface_begin(Mesh.PRIMITIVE_LINES)
	# Ромб под бойцом: цвет — пояс
	var i := 0
	while i + 2 < rows.size():
		var x: float = rows[i]
		var z: float = rows[i + 1]
		var c: Color = BAND_COL[clampi(int(rows[i + 2]), 0, 3)]
		var y: float = GameManager.get_terrain_height(x, z) + LIFT
		var a := Vector3(x - DOT, y, z)
		var b := Vector3(x, y, z - DOT)
		var d := Vector3(x + DOT, y, z)
		var e := Vector3(x, y, z + DOT)
		_seg(a, b, c); _seg(b, d, c); _seg(d, e, c); _seg(e, a, c)
		i += 3
	# Фронт отряда: отрезок по полуширине и стрелка нормали
	var q := 0
	while q + 14 < recs.size():
		var flag: int = int(recs[q + 11])
		var fx: float = recs[q + 2]
		var fz: float = recs[q + 3]
		var y2: float = GameManager.get_terrain_height(fx, fz) + LIFT + 0.25
		var f := Vector3(fx, y2, fz)
		if flag == 1:
			var w := SIDE_COL[3]
			_seg(f + Vector3(-0.6, 0, 0), f + Vector3(0.6, 0, 0), w)
			_seg(f + Vector3(0, 0, -0.6), f + Vector3(0, 0, 0.6), w)
		elif flag == 0:
			var col: Color = SIDE_COL[clampi(int(recs[q + 1]), 0, 2)]
			var n := Vector3(recs[q + 4], 0.0, recs[q + 5])
			var t := Vector3(-n.z, 0.0, n.x)
			var hw: float = maxf(recs[q + 6], 0.8)
			# Две линии рядом — толщина видна с любой высоты камеры
			_seg(f - t * hw, f + t * hw, col)
			_seg(f - t * hw - n * 0.12, f + t * hw - n * 0.12, col)
			var tip := f + n * 1.6
			_seg(f, tip, col)
			_seg(tip, tip - n * 0.5 + t * 0.35, col)
			_seg(tip, tip - n * 0.5 - t * 0.35, col)
		q += 15
	_im.surface_end()
