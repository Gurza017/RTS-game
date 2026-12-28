extends Building
## СТРОЙПЛОЩАДКА (фундамент).
##
## Ставится вместо готового здания, когда игрок заказал постройку у рабочего.
## Ресурсы списываются В МОМЕНТ РАЗМЕЩЕНИЯ (как и раньше — см. Main._placing_refund),
## а сама постройка растёт, только пока рядом стоит хотя бы один рабочий
## с молотком. По готовности площадка подменяет себя настоящим зданием.
##
## Файл НАМЕРЕННО без class_name: подключается через load(), поэтому не зависит
## от global_script_class_cache.cfg (тот же приём, что у FormationPreview).
## Наследование от Building даёт бесплатно: группы зданий, кольцо выделения,
## take_damage и клик мышью.

signal built(new_building)

# Что строим: ключ из game_settings.BUILDING_SPRITES ("barracks"/"smithy"/"mine")
var target_id: String   = ""
var target_name: String = "Здание"
var build_time: float   = 12.0
var progress: float     = 0.0

# Рабочие, которые СЕЙЧАС стучат молотками по этой стройке
var _builders: Array = []
var _done: bool = false

## СТРОЙКА, КОТОРОЙ РАБОЧИЕ НЕ НУЖНЫ. Так ставится Замок: он бесплатен, а на
## момент его закладки рабочих на карте ещё нет вовсе — их спавнит сам Замок
## уже после постройки. Требуй он бригаду, партия просто не началась бы
var self_building: bool = false

# Вклад КАЖДОГО дополнительного рабочего в скорость стройки (см. _process)
const BUILDER_SPEEDUP := 0.6

var _fill_node: MeshInstance3D = null   # растущий «сруб» (только запасной вид)
var _fill_full_h: float = 1.0
## Спрайт стройки; пока он есть, процедурных лесов не строим вовсе
var _site_sprite: MeshInstance3D = null
var _site_tex: Texture2D = null

## СЧЁТЧИК ГОТОВНОСТИ 1%–100% над стройкой. Работает одинаково для обоих
## визуалов (картинка стройки и запасные леса) — висит над зданием независимо
## от того, что нарисовано ниже. Ребёнок узла, поэтому исчезает сам собой в
## _complete() вместе со всей площадкой — отдельно прятать не нужно
var _progress_label: Label3D = null

const _UCfg   := preload("res://scripts/unit_stats_config.gd")
const _House  := preload("res://scripts/House.gd")
const _Tower  := preload("res://scripts/Tower.gd")
const _Archery := preload("res://scripts/Archery.gd")
const _SheepPen := preload("res://scripts/SheepPen.gd")
const _BBUtil2 := preload("res://scripts/BillboardUtil.gd")
const _OptCS := preload("res://scripts/perf_config.gd")

## ── СТРОЙКА УБИРАЕТ РУИНУ ПОД СОБОЙ (ТЗ 16.12.2026, п. 10) ────────────────
## Скриншот: целый домик нарисован поверх сломанной постройки. Руина — не
## здание (в проверке места её нет), и новый фундамент вставал прямо на неё:
## два спрайта в одной точке. Площадка сносит руины, чей центр лежит в её
## основании (+ RUIN_CLEAR_PAD); руины рудника и логова не трогаются — у них
## своя отстройка
const RUIN_CLEAR_PAD := 0.8
static var ruins_cleared: int = 0
func _clear_ruins_under() -> void:
	if not _OptCS.site_clears_ruin or not is_inside_tree():
		return
	var p: Vector3 = global_position
	var hx: float = build_size.x * 0.5 + RUIN_CLEAR_PAD
	var hz: float = build_size.z * 0.5 + RUIN_CLEAR_PAD
	for r in get_tree().get_nodes_in_group("ruins"):
		if r == null or not is_instance_valid(r) or r.is_queued_for_deletion():
			continue
		var rid: String = String(r.get_meta("ruin_building_id", ""))
		if rid == "mine" or rid == "troll_lair":
			continue
		var q: Vector3 = (r as Node3D).global_position
		if absf(q.x - p.x) > hx or absf(q.z - p.z) > hz:
			continue
		if r.get_parent() != null:
			r.get_parent().remove_child(r)
		r.queue_free()
		ruins_cleared += 1

func _ready() -> void:
	call_deferred("_clear_ruins_under")
	display_name = "Стройка: " + target_name
	# У недостроя мало здоровья — его легко снести, пока он не готов.
	# Значение крутится в конфиге: BUILDINGS["construction_site"].max_hp
	max_health = _UCfg.building_stat("construction_site", "max_hp", 120.0)
	is_dropoff = false
	# building_id пустой: цветной спрайт готового здания тут не нужен,
	# у стройки свой процедурный вид (леса + растущий сруб)
	building_id = ""
	sprite_path = ""
	# ПОРОГ ВИДИМОСТИ СТРОЙКИ. В балансной таблице у всех зданий build_time = 0
	# («строится мгновенно» — отладочная настройка владельца), и площадка
	# исчезала бы в том же кадре, в котором появилась: картинку стройки увидеть
	# было бы негде. Число живёт в конфиге (CONSTRUCTION_MIN_SEC), поставить 0 —
	# вернуть прежнее мгновенное появление
	build_time = maxf(build_time, _UCfg.CONSTRUCTION_MIN_SEC)
	# СЛОЖНОСТЬ КРУТИТ ТЕМП СТРОЙКИ ТОЛЬКО У ПРОТИВНИКА (см.
	# game_difficulty_config.build_time). Порог видимости применён ДО неё:
	# «стройку должно быть видно» — требование интерфейса, а не баланса, и
	# ускоренная стройка ИИ не имеет права его отменять
	build_time = _Diff.build_time(faction, build_time)
	super._ready()
	add_to_group("construction_sites")
	_build_progress_label()
	if _OptCS.site_clear_veg:
		call_deferred("_clear_veg_under")

## ── РАСТИТЕЛЬНОСТЬ ПОД ФУНДАМЕНТОМ УБИРАЕТСЯ (ТЗ 28.11.2026, п. 7) ─────────
## Куст посреди стройки просвечивал сквозь леса, дерево в задней половине
## фундамента торчало сквозь башню. Полоса — фундамент: по ширине габарит,
## по глубине от задней грани до передней (wall_front_z). Кусты и деревья
## перед фасадом и сбоку остаются. Отложено: позицию задают после add_child
var veg_cleared: int = 0
func _clear_veg_under() -> void:
	if not is_inside_tree():
		return
	var c: Vector3 = global_position
	var hx: float = build_size.x * 0.5
	var hz: float = build_size.z * 0.5
	var front: float = wall_front_z()
	if GameManager.veg != null:
		veg_cleared += GameManager.veg.remove_decor_in(c.x - hx - 0.3, c.x + hx + 0.3,
			c.z - hz - 0.3, c.z + front + 0.5)
	for n in GameManager.nodes_in_group_cached("resource_nodes"):
		if not is_instance_valid(n):
			continue
		var rn := n as ResourceNode
		if rn == null or rn.resource_type != Constants.RESOURCE_WOOD:
			continue
		var p: Vector3 = rn.global_position
		if absf(p.x - c.x) <= hx + 0.2 and p.z >= c.z - hz - 0.3 and p.z <= c.z + front:
			veg_cleared += 1
			rn.queue_free()

# ─────────────────────────────────────────────────────────────────────────────
# ВИД НЕДОСТРОЯ
#
# ОСНОВНОЙ — картинка стройки из папки process_building_destroeyrs:
# Castle_Construction для замка и House_Construction для всего остального.
# Она рисуется ровно тем же способом, что и готовое здание (тот же квад по
# пропорциям картинки, тот же материал без доворота к камере, та же поправка
# на наклон камеры), поэтому недострой и достроенное здание совпадают по
# габаритам и не «прыгают» в момент подмены.
#
# ЗАПАСНОЙ — прежние процедурные леса с растущим срубом. Остаются на случай,
# когда картинки нет на диске: правило проекта — визуал никогда не роняет игру.
# ─────────────────────────────────────────────────────────────────────────────
func _build_visual() -> void:
	# Форму попадания заводит база (см. Building._add_pick_shape): дальше её
	# подгоняют под картинку стройки тем же способом, что и у готового здания
	_add_pick_shape()

	if _build_site_sprite():
		# Маркер выделения — общий для всех построек, и по картинке стройки он
		# подгоняется тем же способом, что и по готовому зданию
		selection_ring = make_selection_marker()
		add_child(selection_ring)
		_fit_marker_to_sprite(_site_tex, _site_sprite.mesh as QuadMesh)
		# И форма попадания луча — по той же картинке (см. Building)
		_fit_pick_to_sprite(_site_tex, _site_sprite.mesh as QuadMesh)
		return

	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.46, 0.32, 0.16)
	wood.roughness = 0.95

	# Помост-основание
	var base := MeshInstance3D.new()
	var base_box := BoxMesh.new()
	base_box.size = Vector3(build_size.x, 0.18, build_size.z)
	base_box.material = wood
	base.mesh = base_box
	base.position.y = 0.09
	add_child(base)

	# Четыре угловые стойки
	var hx: float = build_size.x * 0.5 - 0.12
	var hz: float = build_size.z * 0.5 - 0.12
	for corner in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(-hx, hz), Vector2(hx, hz)]:
		var post := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.14, build_size.y, 0.14)
		pb.material = wood
		post.mesh = pb
		post.position = Vector3(corner.x, build_size.y * 0.5, corner.y)
		add_child(post)

	# Растущий сруб: высота = доля готовности
	_fill_full_h = maxf(build_size.y - 0.25, 0.3)
	_fill_node = MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(build_size.x * 0.78, _fill_full_h, build_size.z * 0.78)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.55, 0.53, 0.48)
	stone.roughness = 0.9
	fb.material = stone
	_fill_node.mesh = fb
	add_child(_fill_node)
	_apply_progress_visual()

	# Тот же маркер выделения, что и у готовых зданий
	selection_ring = make_selection_marker()
	add_child(selection_ring)

## РАЗМЕР ЦИФР ГОТОВНОСТИ. Ровно вдвое больше прежних 44: счётчик читается
## с обычного игрового зума, а не только когда камера уткнулась в стройку.
const PROGRESS_FONT_SIZE := 88
## ТЁМНАЯ ОБВОДКА. Стройка стоит на траве, на камне, в тени леса и на фоне
## собственных лесов — светлые цифры без контура сливались с любым из них.
## Держится пропорционально кеглю (≈30% высоты буквы), иначе на удвоенном
## шрифте прежние 10 px выглядели бы волоском
const PROGRESS_OUTLINE := 26
## Цвет обводки задаётся ЯВНО, а не по умолчанию: Label3D наследует
## outline_modulate из темы проекта, и «по умолчанию чёрный» — не гарантия
const PROGRESS_OUTLINE_COLOR := Color(0.05, 0.04, 0.03, 1.0)

## Текстовый счётчик готовности над стройкой (см. поле _progress_label выше)
func _build_progress_label() -> void:
	_progress_label = Label3D.new()
	_progress_label.name = "BuildProgressLabel"
	_progress_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_progress_label.no_depth_test = true
	_progress_label.font_size = PROGRESS_FONT_SIZE
	_progress_label.outline_size = PROGRESS_OUTLINE
	_progress_label.outline_modulate = PROGRESS_OUTLINE_COLOR
	_progress_label.modulate = Color(1.0, 0.92, 0.55)
	# Цифры стали вдвое выше, а привязаны они по ЦЕНТРУ строки: на прежней высоте
	# нижняя половина текста заехала бы на крышу стройки. Поднимаем на половину
	# прибавки кегля (font_size × pixel_size — это высота строки в метрах)
	_progress_label.position.y = build_size.y + 1.0 \
		+ float(PROGRESS_FONT_SIZE - 44) * _progress_label.pixel_size * 0.5
	_progress_label.text = "1%"
	add_child(_progress_label)

func _update_progress_label() -> void:
	if _progress_label == null or not is_instance_valid(_progress_label):
		return
	var pct: int = clampi(int(round(progress / maxf(build_time, 0.01) * 100.0)), 1, 100)
	_progress_label.text = "%d%%" % pct

# Сруб растёт снизу вверх: масштабируем по Y и поднимаем на половину высоты
func _apply_progress_visual() -> void:
	_update_progress_label()
	# У картинки стройки стадий нет — она одна на весь срок работ
	if _fill_node == null:
		return
	var frac: float = clampf(progress / maxf(build_time, 0.01), 0.02, 1.0)
	_fill_node.scale.y = frac
	_fill_node.position.y = _fill_full_h * frac * 0.5

## Площадка «достроена» — это _done, а не полный запас: базовый
## Building.repair_done (ремонт, ТЗ 19.09) отвечал true на свежей площадке
## с полным запасом, и рабочий бросал стройку на первом же тике
## (qa_fog E4-E6, qa_ai 3/4/7 в шлюзе gate6)
func repair_done() -> bool:
	return _done

func add_builder(w: Node) -> void:
	if not (w in _builders):
		_builders.append(w)
	# Дошёл хоть один — площадка достижима: метка отказа (Worker.
	# abandon_unreachable_build, ТЗ 10.12.2026 п. 3) была ложной, снимаем
	if has_meta("unreachable_giveups"):
		remove_meta("unreachable_giveups")

func remove_builder(w: Node) -> void:
	_builders.erase(w)

func builder_count() -> int:
	_builders = _builders.filter(func(b): return is_instance_valid(b))
	return _builders.size()

## Картинка стройки. false — её нет, строим процедурные леса
func _build_site_sprite() -> bool:
	var path: String = GameManager.construction_sprite_path(faction, target_id)
	if path.is_empty() or not ResourceLoader.exists(path):
		return false
	var tex := load(path) as Texture2D
	if tex == null:
		return false
	var quad := QuadMesh.new()
	# Картинка стройки общая «домовая»; у узких построек (башня) она рисуется
	# в долю — BUILDINGS[*].construction_scale, по умолчанию 1.0
	quad.size = sprite_quad_size(tex, build_size) \
		* _UCfg.building_stat(target_id, "construction_scale", 1.0)
	quad.material = _BBUtil2.make_building_material(tex)
	# Моргание белым по клику рабочими (Building.flash_accept, письмо
	# 12.11.2026): у недостроя материал не запоминался, и flash_accept молча
	# ничего не делал — «по стройке клик без отклика»
	if _OptCS.build_click_ack:
		_sprite_mat = quad.material as ShaderMaterial
	_site_sprite = MeshInstance3D.new()
	_site_sprite.name = "ConstructionSprite"
	_site_sprite.mesh = quad
	# Низ на грунте, как у любой постройки (см. Building._maybe_load_building_sprite)
	_site_sprite.position.y = quad.size.y * 0.5
	# Стройка стоит там же, где встанет рисунок готового здания (ТЗ 12.10.2026)
	_site_sprite.position.z = Building.front_shift_for(String(target_id), tex, quad)
	var r: Rect2 = _BBUtil2.opaque_rect(tex)
	var base_y: float = quad.size.y * (1.0 - r.end.y) * _BBUtil2.V_STRETCH
	# ── ПОДОШВА НЕДОСТРОЯ = ПОДОШВА ГОТОВОГО ЗДАНИЯ (ТЗ 26.11.2026, п. 1) ───
	# Сдвиг выше считается по ширине КАРТИНКИ СТРОЙКИ (она уже и ниже рисунка
	# здания), и нарисованный низ лесов ложился на землю не там, где у фантома
	# и у готового здания: у замка на 0.69 м ближе, у рынка на 0.42 дальше.
	# Ставим низ лесов ровно на линию земли готового рисунка
	if _OptCS.site_foot_match:
		var ff: float = Building.finished_foot_z(String(target_id), faction, build_size)
		if is_finite(ff):
			_site_sprite.position.z = ff + base_y
		elif _OptCS.site_centre_flat:
			# У готового здания рисунка нет (овцеферма — ограда вокруг начала):
			# леса стояли низом в центре площадки и рисовались на полвысоты
			# ВЫШЕ места, где встанет ферма (ТЗ 28.11.2026, п. 2). Середина
			# рисунка лесов — на начало: экранная вертикаль v = y − z
			var top_y: float = quad.size.y * (1.0 - r.position.y) * _BBUtil2.V_STRETCH
			_site_sprite.position.z = (base_y + top_y) * 0.5
	# Передняя стена для строителей — основание СДВИНУТОГО рисунка (ТЗ 14.10):
	# у FRONT_EDGE 0.6 рабочий стоял за картинкой, под её глубиной
	_draw_z = _site_sprite.position.z
	add_child(_site_sprite)
	_site_tex = tex
	# Обмер рисунка — для точек стояния строителей (edge_distance): нарисованный
	# фундамент уже коробки габарита, и рабочий обязан стоять у РИСУНКА
	_draw_half_w = quad.size.x * r.size.x * 0.5
	_draw_cx     = quad.size.x * (r.position.x + r.size.x * 0.5 - 0.5)
	_draw_base_y = base_y
	# Точка сортировки — у земли под низом лесов (Building.sort_push): строитель
	# у передней грани рисуется поверх картинки, а не за ней
	if _OptCS.build_stand_close:
		(quad.material as ShaderMaterial).set_shader_parameter("depth_push", Building.sort_push(base_y))
	return true

## НАСКОЛЬКО РАБОЧИЙ ОТСТУПАЕТ ОТ СТЕНЫ, встав на работу. Ровно на длину
## вытянутых с доской рук: молоток должен доставать до лесов, а не махать
## воздухом в метре от них. Читает и Worker._process_build — порог прихода и
## точка стояния обязаны быть согласованы, иначе рабочий «доходит» раньше,
## чем встаёт куда надо (та же связка, что SLOT_ARRIVE/SLOT_SETTLE у жилы)
const WORK_PAD := 0.25

## РАССТОЯНИЕ ОТ ЦЕНТРА ПЛОЩАДКИ ДО ЕЁ СТЕНЫ по направлению dir (в плане).
##
## Раньше здесь стоял maxf(build_size.x, build_size.z) * 0.5 — радиус описанной
## окружности. У прямоугольной постройки (барак 6×4) это значит, что с КОРОТКОЙ
## стороны рабочий останавливался на метр дальше стены, и именно так выглядит
## жалоба «стоит на расстоянии от фундамента». Теперь считается честное
## пересечение луча из центра с коробкой габарита: с любой стороны рабочий
## подходит к своей стене, а не к воображаемому кругу вокруг здания
## ── СТЕНА — ПО РИСУНКУ, А НЕ ПО КОРОБКЕ (спринт 19, письмо 9) ─────────────
## Картинка стройки — вертикальный билборд, низ которого стоит в ЦЕНТРЕ
## габарита: нарисованный фундамент лежит на центральной линии, а коробка
## габарита тянется ещё на hz к камере. Рабочий у «стены» коробки (у крепости
## это 4 м от центра) стоял на экране в трёх метрах НИЖЕ нарисованных досок —
## скриншот владельца «зазор между фундаментом и рабочими». Теперь стена по
## направлению к камере (+Z) — это низ рисунка (FRONT_EDGE от центра), вбок —
## полуширина рисунка, назад (за картинку) — прежняя коробка
const FRONT_EDGE := 0.6

func edge_distance(dir: Vector3) -> float:
	var hx: float = build_size.x * 0.5
	var hz: float = build_size.z * 0.5
	if _draw_half_w >= 0.0:
		hx = minf(hx, _draw_half_w)
		if dir.z > 0.0:
			hz = maxf(wall_front_z(), 0.05) if _OptCS.build_stand_close else maxf(FRONT_EDGE, _draw_z)
	var dx: float = absf(dir.x)
	var dz: float = absf(dir.z)
	var n: float = sqrt(dx * dx + dz * dz)
	if n < 0.001:
		return maxf(hx, hz)
	# Луч единичной длины: до какой из двух пар стен он дотянется раньше
	dx /= n
	dz /= n
	var tx: float = hx / dx if dx > 0.0001 else INF
	var tz: float = hz / dz if dz > 0.0001 else INF
	return minf(tx, tz)

## Точка, куда рабочему идти: край площадки, а не её центр.
## Запас за габаритом — WORK_PAD (25 см): рабочий стоит ВПЛОТНУЮ к стене/лесам
func work_position(from: Vector3) -> Vector3:
	var o := from - global_position
	o.y = 0.0
	if o.length() < 0.01:
		o = Vector3.FORWARD
	var hx: float = build_size.x * 0.5
	var hz: float = build_size.z * 0.5
	# ── СПЕРЕДИ — ОТРЕЗОК НАРИСОВАННОГО ОСНОВАНИЯ (письмо 12) ──────────────
	# Точка стояния — ближайшая к рабочему точка стены: спереди это отрезок
	# |x| ≤ полуширины рисунка на z = FRONT_EDGE, и рабочий встаёт ПОД СОБОЙ,
	# а не в одной точке с остальными; сзади и сбоку — периметр коробки
	if _draw_half_w >= 0.0:
		hx = minf(hx, _draw_half_w)
		# ── ВПЛОТНУЮ К ПЕРЕДНЕЙ ГРАНИ ФУНДАМЕНТА (ТЗ 26.11.2026, п. 2) ──────
		# Прежняя линия max(FRONT_EDGE, _draw_z) + WORK_PAD держалась точки
		# сортировки КВАДА (на _draw_base_y перед нарисованной стеной), и к
		# ней рабочий ещё добирал не доходя BUILD_STAND_PAD: от низа лесов
		# 0.9-1.9 м. Сортировка теперь у подошвы (sort_push) — линия у грани
		if _OptCS.build_stand_close:
			var fz: float = wall_front_z()
			if o.z > fz:
				return global_position + Vector3(clampf(o.x, -hx, hx), 0.0, fz + STAND_FRONT_GAP)
		elif o.z > 0.0:
			var cx: float = clampf(o.x, -hx, hx)
			return global_position + Vector3(cx, 0.0, maxf(FRONT_EDGE, _draw_z) + WORK_PAD)
	var dir: Vector3 = o.normalized()
	return global_position + dir * (edge_distance(dir) + WORK_PAD)

# Недострой считает прогресс — тикает, пока не готов
func _needs_tick() -> bool:
	return not _done

func _process(delta: float) -> void:
	super._process(delta)
	if _done:
		return
	var n := builder_count()
	if n <= 0:
		if not self_building:
			return    # без рабочих стройка стоит
		progress += delta
		_apply_progress_visual()
		if progress >= build_time:
			_complete()
		return
	# АРТЕЛЬ: каждый следующий рабочий ускоряет стройку, но с убывающей
	# отдачей. 1 рабочий — ×1.0, 2 — ×1.6, 3 — ×2.2, 5 — ×3.4.
	# Убывание намеренное: иначе выгодно было бы сгонять на фундамент всех
	# рабочих базы, и экономика на время стройки останавливалась бы
	# Улучшение рабочего «темп стройки» (forge bonus_build, доля): та же ставка
	# на всю артель — стройку ведёт площадка, а не каждый рабочий отдельно
	progress += delta * (1.0 + float(n - 1) * BUILDER_SPEEDUP) \
		* (1.0 + GameManager.unit_bonus(faction, "worker", "bonus_build"))
	_apply_progress_visual()
	if progress >= build_time:
		_complete()

func _complete() -> void:
	if _done:
		return
	_done = true
	var parent := get_parent()
	var pos := global_position
	var f := faction
	var made: Building = _make_target()
	if made != null and parent != null:
		made.faction = f
		# Загон встаёт сразу с пятью овцами (ТЗ 24.09.2026, п. 1)
		if "stock_on_ready" in made:
			made.set("stock_on_ready", true)
		parent.add_child(made)
		made.global_position = pos
		# Вид башни из меню рабочего (tower_two_kinds): лучники или баллиста сразу
		var tk: String = String(get_meta("tower_kind", ""))
		if tk != "" and made.has_method("apply_tower_kind"):
			made.call("apply_tower_kind", tk)
		built.emit(made)
		GameManager.note_building_done(f)
	# Рабочих отпускаем: стройка кончилась, пусть возвращаются к делам.
	# Кто стоял ЗА рисунком готового здания — выходит на линию перед ним
	# (ТЗ 14.10.2026, п. 1: «после постройки замка рабочих не видно»)
	var live: Array = []
	for b in _builders:
		if is_instance_valid(b):
			live.append(b)
	# Идущие к стройке (ещё не встали в артель) — тоже: их цель исчезает, и
	# встали бы они там, где их застал конец стройки, — часто за рисунком
	for w in get_tree().get_nodes_in_group(Constants.unit_group(f)):
		if w == null or not is_instance_valid(w) or not (w is Worker) or live.has(w):
			continue
		if (w as Worker).build_target == self:
			live.append(w)
	var stands: Dictionary = front_stands(made, live) if made != null else {}
	# АВТОНАЙМ НА ЗАГОН (ТЗ 02.11.2026, экономика п. 1): строители готового
	# загона игрока сразу встают на него фермерами — до вместимости
	# SHEEP_PEN_WORKERS; лишние (и у кого очередь стройки) отпускаются как прежде
	var hired: Dictionary = {}
	if made != null and is_instance_valid(made) \
			and f == Constants.FACTION_PLAYER and made.has_method("pick_sheep_for") \
			and made.has_method("workers_here"):
		var n_here: int = int(made.call("workers_here"))
		for b in live:
			if n_here >= _UCfg.SHEEP_PEN_WORKERS:
				break
			if not (b is Worker) or (b as Unit).is_dead() or not (b as Worker)._build_queue.is_empty():
				continue
			(b as Worker).build_target = null
			(b as Worker).command_farm_pen(made)
			hired[b] = true
			n_here += 1
	for b in live:
		if hired.has(b):
			continue
		if b.has_method("on_construction_finished"):
			b.on_construction_finished(stands.get(b, Vector3.INF))
	_builders.clear()
	queue_free()

## ── ЛИНИЯ ПЕРЕД ГОТОВЫМ ЗДАНИЕМ (ТЗ 14.10.2026, п. 1) ──────────────────────
## Рисунок постройки сдвинут к камере (Building._draw_z), и рабочий, стучавший
## у задней или боковой стены коробки, после закладки готового здания
## оказывается ЗА картинкой: на скриншоте у достроенной крепости виден один
## рабочий из пяти. Спрятанных (позади линии основания рисунка и в пределах
## его ширины с запасом) ставим в ряд перед основанием, по порядку их X —
## пути не пересекаются; кто и так виден, остаётся на месте.
## Ответ: рабочий → точка; кого не трогаем, в словаре нет
const FRONT_STAND_GAP := 1.3     # от основания рисунка к камере, м
const FRONT_STAND_STEP := 0.9    # шаг рабочих в ряду, м
const FRONT_HIDE_PAD := 0.6      # запас ширины рисунка: край силуэта тоже прячет

static func front_stands(bld: Building, workers: Array) -> Dictionary:
	var out: Dictionary = {}
	if bld == null or not is_instance_valid(bld) or bld._draw_half_w < 0.0:
		return out
	var o: Vector3 = bld.global_position
	var cx: float = o.x + bld._draw_cx
	var hw: float = bld._draw_half_w
	var line_z: float = o.z + bld._draw_z
	# Сортировка у подошвы (build_stand_close): прячет только стоящий за
	# передней гранью фундамента, ряд встаёт у неё же
	var hide_pad: float = 0.3
	var gap: float = FRONT_STAND_GAP
	if _OptCS.build_stand_close:
		line_z = o.z + bld.wall_front_z()
		hide_pad = STAND_FRONT_GAP * 0.5
		gap = STAND_FRONT_GAP + 0.3
	var hidden: Array = []
	for w in workers:
		if w == null or not is_instance_valid(w) or not (w is Node3D):
			continue
		var p: Vector3 = (w as Node3D).global_position
		if p.z < line_z + hide_pad and absf(p.x - cx) < hw + FRONT_HIDE_PAD:
			hidden.append(w)
	if hidden.is_empty():
		return out
	hidden.sort_custom(func(a, b): return (a as Node3D).global_position.x < (b as Node3D).global_position.x)
	var per_row: int = maxi(1, int(floor(hw * 2.0 / FRONT_STAND_STEP)) + 1)
	var n: int = hidden.size()
	for i in range(n):
		var row: int = i / per_row
		var in_row: int = mini(per_row, n - row * per_row)
		var k: int = i - row * per_row
		var x: float = cx + (float(k) - float(in_row - 1) * 0.5) * FRONT_STAND_STEP
		var z: float = line_z + gap + float(row) * FRONT_STAND_STEP
		out[hidden[i]] = Vector3(x, o.y, z)
	return out

## ── ФАБРИКА ЗДАНИЙ ОДНА НА ПРОЕКТ ─────────────────────────────────────────
## Мгновенная постройка (unit_stats_config `instant_build`) обходит стадию
## стройки, но НЕ фабрику: класс по id знает ровно одно место. Статический
## вход нужен, чтобы её можно было позвать без площадки
static func make_building(id: String) -> Building:
	var tmp := new()
	tmp.target_id = id
	var made: Building = tmp._make_target()
	tmp.free()
	return made

func _make_target() -> Building:
	match target_id:
		"barracks": return Barracks.new()
		"archery":  return _Archery.new()
		"stable":   return load("res://scripts/Stable.gd").new()
		"siege_workshop": return load("res://scripts/SiegeWorkshop.gd").new()
		"tower":    return _Tower.new()
		"smithy":   return Smithy.new()
		"mine":     return Mine.new()
		"sheep_pen": return _SheepPen.new()
		"castle":   return Castle.new()
		"market":   return load("res://scripts/Market.gd").new()
		"storehouse": return load("res://scripts/Storehouse.gd").new()
		"stakes", "hedgehog":
			var fw: Building = load("res://scripts/fort/FieldWork.gd").new()
			fw.set("work_id", target_id)
			return fw
	# Три дома — один скрипт с разной картинкой (House.variant_id)
	if _UCfg.is_house(target_id):
		var h: Building = _House.new()
		h.variant_id = target_id
		return h
	return null
