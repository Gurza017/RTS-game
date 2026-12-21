extends RefCounted

## Насколько растение уступает бойцу по глубине, В СВОИХ РОСТАХ.
## ОТХОД ОТ КАМЕРЫ ТОПИТ ДЕКОРАЦИЮ В ГРУНТ, И ЦЕНА СЧИТАЕТСЯ ТОЧНО.
## Камера смотрит под 45°: на экранной высоте s метров над точкой земли
## нарисован грунт, который лежит ровно на s метров ГЛУБЖЕ (s / cos45 метров
## дальше по земле, и та же s по оси взгляда). Значит отход на P метров прячет
## под грунтом ВСЕ пиксели ниже P экранных метров — не «слегка притапливает», а
## отрезает низ рисунка. Первая версия спринта 15 толкала растение на его
## полный рост (дерево 5.0 м экранной высоты против отхода 7.05 м) — и
## qa_visual_smoke показал «объекта на экране нет вовсе».
##
## ПОЭТОМУ ДЕКОРАЦИЮ НЕ ТОЛКАЮТ ВОВСЕ, А БОЙЦА ПРИПОДНИМАЮТ К КАМЕРЕ
## (mm_unit_sprite, depth_lift): грунт того, кто БЛИЖЕ, перекрыть не может, и
## у подъёма нет этой цены. Ручка оставлена — она законна для того, у кого
## рисунок и так лежит на земле.
const DEPTH_PUSH_HEIGHTS := 0.0
## ═══════════════════════════════════════════════════════════════════════════
## ОБЩИЙ MultiMesh ДЛЯ РАСТИТЕЛЬНОСТИ (деревья и кусты)
## ═══════════════════════════════════════════════════════════════════════════
## ПОЧЕМУ. Каждое растение несло СВОЙ ShaderMaterial — иначе не раздать
## индивидуальную фазу и длительность колыхания (см. BillboardUtil.make_wind_material),
## а без разброса лес машет одним куском. Материал у каждого свой ⇒ батчинга нет
## ⇒ вызов отрисовки на каждое растение.
##
## ЗАМЕР, ради которого всё это (qa_veg, вся карта в кадре, АРМИИ НЕТ,
## RTX 4070): 1762 вызова отрисовки, 75 кадров в секунду. То есть декорация
## одна упирала игру в 75 к/с ещё до появления первого бойца — при цели в
## 100-120. В обычном приближённом кадре этого не видно (qa_march_perf даёт 131
## вызов на 810 бойцах), потому что лес туда просто не попадает; но армией в
## пятнадцать тысяч командуют именно с отдалённой камеры.
##
## КАК. Разброс переехал в instance-цвет (use_colors), как это уже сделано у
## бойцов в FarUnitRenderer, и весь лес одного сорта рисуется одним вызовом.
## Вид при этом не меняется ни на кадр: те же ленты, та же фаза, тот же цикл.
##
## УСТРОЙСТВО ТО ЖЕ, ЧТО У БОЙЦОВ, и по тем же причинам:
##   • бакет на ленту кадров, ключ — текстура + пропорции квада;
##   • теневой PackedFloat32Array, одна подача set_buffer на бакет за кадр;
##   • ВСЕ записи в буфер живут ВНУТРИ класса Bucket. Packed-массивы в GDScript
##     копируются при записи снаружи (см. FarUnitRenderer).
##
## ЧЕМ ОТЛИЧАЕТСЯ ОТ БОЙЦОВ. Растение не ходит: запись в буфер идёт ОДИН РАЗ
## при посадке и дальше не трогается вовсе. flush() поэтому зовётся не каждый
## кадр, а только когда что-то поменялось (посадка, рубка, пень) — за это и
## отвечает флаг dirty.
##
## РАЗМЕР — МАСШТАБОМ ЭКЗЕМПЛЯРА, А НЕ СВОИМ МЕШЕМ. У куста размер случайный,
## у дерева — свой на сорт; меш у бакета один, поэтому в бакете лежит квад
## ЕДИНИЧНОЙ ширины с пропорциями кадра, а настоящий размер задаётся
## равномерным масштабом в трансформе.

const _SHADER := preload("res://shaders/veg_multimesh.gdshader")
const _BB     := preload("res://scripts/BillboardUtil.gd")

const GROW_STEP := 256

class Bucket:
	## 12 float трансформа + 4 float цвета (TRANSFORM_3D + use_colors)
	const STRIDE := 16

	var mmi: MultiMeshInstance3D
	var mm: MultiMesh
	## Материал бакета. Хранится ссылкой, потому что в него дописывается маска
	## тумана уже после создания (см. VegetationRenderer.set_fog)
	var mat: ShaderMaterial = null
	var free: Array = []
	var capacity: int = 0
	var buf: PackedFloat32Array = PackedFloat32Array()
	var dirty: bool = false
	## Бакет деревьев с глубиной по подошве (см. mark_tree)
	var tree_depth: bool = false

	func grow(step: int) -> void:
		var new_cap: int = capacity + step
		buf.resize(new_cap * STRIDE)
		for i in range(capacity, new_cap):
			free.append(i)
		mm.instance_count = new_cap
		capacity = new_cap
		dirty = true

	## Полная запись: положение, равномерный масштаб, фаза и цикл колыхания.
	## Поворота нет вовсе — квад доворачивает к камере шейдер
	func write(idx: int, pos: Vector3, scale: float, phase01: float,
			cycle01: float, mirror: bool = false) -> void:
		var o: int = idx * STRIDE
		# Знак оси X — зеркало рисунка (veg_multimesh: v_flip); длина оси — масштаб
		buf[o]      = -scale if mirror else scale
		buf[o + 1]  = 0.0
		buf[o + 2]  = 0.0
		buf[o + 3]  = pos.x
		buf[o + 4]  = 0.0
		buf[o + 5]  = scale
		buf[o + 6]  = 0.0
		buf[o + 7]  = pos.y
		buf[o + 8]  = 0.0
		buf[o + 9]  = 0.0
		buf[o + 10] = scale
		buf[o + 11] = pos.z
		buf[o + 12] = phase01
		buf[o + 13] = cycle01
		buf[o + 14] = 0.0
		buf[o + 15] = 1.0
		dirty = true

	## Только сила подсветки (COLOR.b, см. veg_multimesh.gdshader). Отдельным
	## методом, а не через write(): подсветка меняется по наведению мыши, то есть
	## потенциально каждый кадр, и переписывать ради неё двенадцать float
	## трансформа незачем
	func write_highlight(idx: int, v: float) -> void:
		var o: int = idx * STRIDE + 14
		if is_equal_approx(buf[o], v):
			return
		buf[o] = v
		dirty = true

	## Только положение: дрожание ствола при рубке. Масштаб и цвет на месте
	func write_pos(idx: int, pos: Vector3) -> void:
		var o: int = idx * STRIDE
		buf[o + 3]  = pos.x
		buf[o + 7]  = pos.y
		buf[o + 11] = pos.z
		dirty = true

	## Спрятать экземпляр: нулевая матрица — вырожденный треугольник, который
	## растеризатор отбрасывает сразу (скрыть экземпляр MultiMesh нельзя)
	func hide_slot(idx: int) -> void:
		var o: int = idx * STRIDE
		for i in range(STRIDE):
			buf[o + i] = 0.0
		dirty = true

	func flush() -> void:
		if not dirty:
			return
		dirty = false
		if capacity > 0:
			mm.set_buffer(buf)

## Место одного растения в общей отрисовке. Класс, а не словарь: ResourceNode
## держит прямую ссылку и двигает себя сам
class Slot:
	var bucket: Bucket
	var index: int
	var scale: float = 1.0
	var phase01: float = 0.0
	var cycle01: float = 0.0
	var pos: Vector3 = Vector3.ZERO
	## Текущая сила подсветки наведения (COLOR.b). Дублируется здесь, чтобы
	## «подсветить уже подсвеченное» не лезло в буфер вообще
	var highlight: float = 0.0
	## Дерево-ресурс (ставит ResourceNode): декор под постройкой убирается
	## списком (remove_decor_in), деревья — своим узлом
	var is_tree: bool = false

	## Порог «сдвинулось» — АБСОЛЮТНЫЙ квадрат расстояния (0.01 мм), а не
	## Vector3.is_equal_approx. У того допуск растёт вместе с величиной
	## координаты: на дереве в ста метрах от центра карты он достигает
	## миллиметра, и затухающее дрожание рубки не доводило ствол до исходной
	## точки — он замирал сдвинутым (стенд qa_veg D2 поймал 0.0008 м). Ровно
	## тот же приём и то же обоснование, что у бойцов в FarUnitRenderer.Slot
	const MOVE_EPS_SQ := 1e-10

	func move_to(p: Vector3) -> void:
		var dx: float = p.x - pos.x
		var dy: float = p.y - pos.y
		var dz: float = p.z - pos.z
		# Неподвижное растение не переписываем: стоящий лес не помечает бакет
		# грязным вовсе, и flush() для него не делает ничего
		if dx * dx + dy * dy + dz * dz < MOVE_EPS_SQ:
			return
		pos = p
		bucket.write_pos(index, p)

var _buckets: Dictionary = {}     # ключ -> Bucket
var _dirty_any: bool = false

## ── МАСКА ТУМАНА ДЛЯ ОСТАНОВКИ КАЧАНИЯ ──────────────────────────────────────
## Растение вне освещённой зоны замирает (см. veg_multimesh.gdshader). Маска
## отдаётся ОДИН РАЗ НА БАКЕТ, а не на растение: бакетов единицы, растений
## тысячи, и вопрос «видно ли меня» решает сам шейдер по мировой точке
## экземпляра. Значения запоминаются, потому что бакеты создаются лениво — по
## мере того, как встречаются новые виды растений, в том числе уже после того,
## как туман собрался
var _fog_tex: Texture2D = null
var _fog_half: Vector2 = Vector2.ZERO

## Подключить маску тумана. Зовёт FogOfWar.setup(); текстура у тумана одна и та
## же на всю партию (обновляется по месту), поэтому вызов нужен ровно один
func set_fog(tex: Texture2D, half: Vector2) -> void:
	_fog_tex = tex
	_fog_half = half
	for k in _buckets:
		_apply_fog_to(_buckets[k])

func _apply_fog_to(b: Bucket) -> void:
	if b == null or b.mat == null or _fog_tex == null:
		return
	b.mat.set_shader_parameter("fog_mask", _fog_tex)
	b.mat.set_shader_parameter("fog_half", _fog_half)

## Ключ бакета: лента плюс пропорции квада. Размер в ключ НЕ входит — он живёт
## в масштабе экземпляра, иначе каждый куст со своим случайным размером
## заводил бы отдельный бакет и смысл затеи пропал бы
static func _key(tex: Texture2D, frames: int, aspect: float) -> String:
	return "%d|%d|%.4f" % [tex.get_rid().get_id(), frames, aspect]

func _get_or_make(tex: Texture2D, frames: int, aspect: float,
		world_root: Node3D) -> Bucket:
	var k := _key(tex, frames, aspect)
	if _buckets.has(k):
		return _buckets[k]
	var b := Bucket.new()

	var quad := QuadMesh.new()
	# Квад ЕДИНИЧНОЙ ВЫСОТЫ: настоящий размер приходит масштабом экземпляра
	quad.size = Vector2(aspect, 1.0)

	var mat := ShaderMaterial.new()
	mat.shader = _SHADER
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("modulate", Color.WHITE)
	mat.set_shader_parameter("alpha_scissor", 0.5)
	mat.set_shader_parameter("frame_count", float(maxi(frames, 1)))
	mat.set_shader_parameter("cycle_min", _BB.WIND_CYCLE_MIN)
	mat.set_shader_parameter("cycle_max", _BB.WIND_CYCLE_MAX)
	mat.set_shader_parameter("v_stretch", _BB.V_STRETCH)
	# ── БОЕЦ РИСУЕТСЯ ПОВЕРХ ТРАВЫ И КУСТОВ (заказ спринта 15) ────────────
	# Глубина куста берётся у его ТОЧКИ НА ЗЕМЛЕ (см. veg_multimesh): до этой
	# правки её не было вовсе, и верхушка куста честно оказывалась ближе
	# собственного корня, перекрывая бойца ПЕРЕД собой. Отхода от камеры
	# сверху нет — цену такого отхода см. у DEPTH_PUSH_HEIGHTS
	mat.set_shader_parameter("ground_depth", 1.0)
	mat.set_shader_parameter("depth_push", DEPTH_PUSH_HEIGHTS)
	# Тот же приоритет, что у прежних материалов растительности: боец рисуется
	# приоритетом 1 и не должен казаться утопленным в куст (см. BillboardUtil)
	mat.render_priority = 0
	quad.material = mat
	b.mat = mat
	_apply_fog_to(b)

	b.mm = MultiMesh.new()
	b.mm.transform_format = MultiMesh.TRANSFORM_3D
	b.mm.use_colors = true
	b.mm.mesh = quad
	b.mm.instance_count = 0

	b.mmi = MultiMeshInstance3D.new()
	b.mmi.name = "Veg_%d" % _buckets.size()
	b.mmi.multimesh = b.mm
	# Пирамиду видимости считает один узел на весь бакет, а растения разбросаны
	# по всей карте: без запаса бакет пропадал бы целиком (см. FarUnitRenderer)
	b.mmi.extra_cull_margin = 16384.0
	world_root.add_child(b.mmi)

	_buckets[k] = b
	return b

## ПОСАДИТЬ РАСТЕНИЕ. `base` — точка на грунте, `height` — высота квада в метрах.
## Квад центрируется на половине высоты сам. Возвращает слот (или null, если
## рисовать нечего)
func plant(tex: Texture2D, base: Vector3, height: float, world_root: Node3D,
		phase01: float = -1.0, cycle01: float = -1.0, mirror: bool = false) -> Slot:
	if tex == null or world_root == null or height <= 0.0:
		return null
	var frames: int = _BB.frame_count(tex)
	var aspect: float = _BB.frame_aspect(tex)
	if aspect <= 0.0:
		aspect = 1.0
	var b := _get_or_make(tex, frames, aspect, world_root)
	if b.free.is_empty():
		b.grow(GROW_STEP)
	var s := Slot.new()
	s.bucket = b
	s.index  = b.free.pop_back()
	s.scale  = height
	# Разброс тот же, что раздавал make_wind_material каждому своему материалу
	s.phase01 = randf() if phase01 < 0.0 else phase01
	s.cycle01 = randf() if cycle01 < 0.0 else cycle01
	s.pos = Vector3(base.x, base.y + height * 0.5, base.z)
	b.write(s.index, s.pos, s.scale, s.phase01, s.cycle01, mirror)
	_dirty_any = true
	_slots.append(s)
	return s

## Все посаженные слоты (кусты, декор, деревья) — для уборки под постройкой
var _slots: Array = []

## ── ДЕРЕВО СОРТИРУЕТСЯ ПО ПОДОШВЕ СТВОЛА (ТЗ 17.12.2026, tree_sort_fix) ──────
## Глубина бакета бралась у СЕРЕДИНЫ квада: дерево ростом 10 м (своя карта,
## масштаб до 2.0) было «ближе» пятиметрового на 1.8 м по оси взгляда, и
## задняя берёза рисовалась поверх передней ёлки. Бакету дерева точка
## опускается на грунт, а общий подъём TREE_DEPTH_LIFT (прежний запас дерева
## масштаба 1.0: 2.5 м × sin 45°) один на все деревья — порядок от роста не
## зависит. TREE_DEPTH_TIE разводит деревья одного ряда (равная глубина — рябь)
const TREE_DEPTH_LIFT := 1.77
const TREE_DEPTH_TIE := 0.03

## Пометить слот деревом-ресурсом (зовёт ResourceNode сразу после plant)
func mark_tree(s: Slot) -> void:
	if s == null or s.bucket == null:
		return
	s.is_tree = true
	if s.bucket.tree_depth or s.bucket.mat == null:
		return
	if not preload("res://scripts/perf_config.gd").tree_sort_fix:
		return
	s.bucket.tree_depth = true
	s.bucket.mat.set_shader_parameter("base_drop", 0.5)
	s.bucket.mat.set_shader_parameter("base_lift", TREE_DEPTH_LIFT)
	s.bucket.mat.set_shader_parameter("base_tie", TREE_DEPTH_TIE)

## Убрать ДЕКОР (кусты, тыквы, листья — всё, что не дерево-ресурс) в
## прямоугольнике x0..x1 × z0..z1 (ТЗ 28.11.2026, п. 7): куст посреди
## фундамента просвечивал сквозь рисунок стройки. Возвращает, сколько убрано
func remove_decor_in(x0: float, x1: float, z0: float, z1: float) -> int:
	var n := 0
	var keep: Array = []
	for e in _slots:
		var s: Slot = e
		if s.bucket == null:
			continue
		if not s.is_tree and s.pos.x >= x0 and s.pos.x <= x1 and s.pos.z >= z0 and s.pos.z <= z1:
			remove(s)
			n += 1
			continue
		keep.append(s)
	_slots = keep
	return n

## Убрать растение (срублено, снесено вместе с картой)
func remove(s: Slot) -> void:
	if s == null or s.bucket == null:
		return
	s.bucket.hide_slot(s.index)
	s.bucket.free.append(s.index)
	s.bucket = null
	_dirty_any = true

## Подсветить растение при наведении (0 — обычное, 1 — подсвечено).
## Помечает бакет грязным только при РЕАЛЬНОМ изменении (см. write_highlight):
## наведение опрашивается по таймеру, и «подсветить то же самое» обязано быть
## бесплатным, иначе лес отдавался бы в RenderingServer на каждом опросе
func set_highlight(s: Slot, v: float) -> void:
	if s == null or s.bucket == null:
		return
	if is_equal_approx(s.highlight, v):
		return
	s.highlight = v
	s.bucket.write_highlight(s.index, v)
	_dirty_any = true

## Сдвинуть растение (дрожание ствола при рубке)
func move(s: Slot, base: Vector3) -> void:
	if s == null or s.bucket == null:
		return
	s.move_to(Vector3(base.x, base.y + s.scale * 0.5, base.z))
	_dirty_any = true

## Отдать накопленное в RenderingServer. В отличие от бойцов зовётся не каждый
## кадр, а только когда что-то изменилось: растение не ходит
func flush() -> void:
	if not _dirty_any:
		return
	_dirty_any = false
	for k in _buckets:
		(_buckets[k] as Bucket).flush()

## Сколько узлов MultiMeshInstance3D заведено (столько же вызовов отрисовки)
func bucket_count() -> int:
	return _buckets.size()

## Сколько мест занято (стенды)
func planted_count() -> int:
	var n := 0
	for k in _buckets:
		var b: Bucket = _buckets[k]
		n += b.capacity - b.free.size()
	return n

## Новая карта: узлы прошлой сцены уже освобождены вместе с миром
func clear_bookkeeping() -> void:
	_buckets.clear()
	_slots.clear()
	_dirty_any = false
