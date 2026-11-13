extends RefCounted
## Ассеты интерфейса из assets/environment/menu ui.
## Файл намеренно без class_name — подключать через preload.
##
## BigBar_Base.png / SmallBar_Base.png — ленты 320x64 из пяти слотов по 64 px:
##   слот 0 — ЛЕВАЯ шапка, слот 2 — СРЕДНЯЯ (тянущаяся) часть,
##   слот 4 — ПРАВАЯ шапка, слоты 1 и 3 пустые.
## Напрямую такую ленту использовать нельзя (пустоты растянулись бы дырами),
## поэтому три куска склеиваются в одну плотную текстуру, пригодную для
## NinePatchRect: боковины фиксированы, центр тянется.
##
## BigBar_Fill.png / SmallBar_Fill.png — сплошные полосы заливки 64x64
## (значимая часть по вертикали вырезается по альфе).

## РЕГИСТР ЗДЕСЬ КРИТИЧЕН. На диске папка называется «menu ui» строчными; было
## написано «menu UI». В редакторе на Windows это сходило с рук — файловая
## система регистр не различает, — но виртуальная файловая система внутри .pck
## регистрозависима НА ЛЮБОЙ ОС. В собранном .exe ResourceLoader.exists() по
## такому пути отвечал false, запасная ветка через globalize_path в пакете тоже
## не работает, и _load_image возвращал null: пропадали курсоры игры и полосы
## здоровья HUD. Ошибка не проявлялась вообще никак до самой сборки
const DIR := "res://assets/environment/menu ui"

# Кэш готовых текстур: склейка делается один раз за запуск
static var _cache: Dictionary = {}

# Ширина боковых шапок склеенной текстуры (для patch_margin у NinePatchRect)
static var _caps: Dictionary = {}

static func big_bar_base() -> Texture2D:
	return _composed_base("BigBar_Base")

static func small_bar_base() -> Texture2D:
	return _composed_base("SmallBar_Base")

static func big_bar_fill() -> Texture2D:
	return _trimmed_fill("BigBar_Fill")

static func small_bar_fill() -> Texture2D:
	return _trimmed_fill("SmallBar_Fill")

## Ширина левой/правой шапки склеенной основы — для patch_margin_left/right
static func cap_width(key: String) -> int:
	if not _caps.has(key):
		_composed_base(key)
	return int(_caps.get(key, 8))

## Курсор игры (Cursor_01 — обычная стрелка)
static func cursor(index: int = 1) -> Texture2D:
	var key := "Cursor_%02d" % index
	if _cache.has(key):
		return _cache[key]
	var img := _load_image(key)
	if img == null:
		return null
	var rect := img.get_used_rect()
	if rect.size.x > 0 and rect.size.y > 0:
		img = img.get_region(rect)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	_hotspots[key] = _tip_of(img)
	return tex

# ── ОСТРИЁ КУРСОРА ───────────────────────────────────────────────────────────
# Input.set_custom_mouse_cursor принимает hotspot — ТОЧКУ КАРТИНКИ, которая
# совпадает с фактическим положением мыши. Раньше передавался Vector2.ZERO,
# то есть левый верхний угол КАДРА. Даже после обрезки по альфе это не остриё:
# у Cursor_01 верхняя строка рисунка начинается не от левого края кадра, и клик
# уходил на несколько пикселей мимо той точки, куда игрок целится, — по краю
# юнита или мелкого куска руды промах был стабильным.
# Берём настоящий кончик стрелки: самый левый непрозрачный пиксель в САМОЙ
# ВЕРХНЕЙ непрозрачной строке.
static var _hotspots: Dictionary = {}

## Остриё курсора в пикселях его текстуры. Считается вместе с загрузкой
## ── ИГРОВОЙ КУРСОР СТАВИТСЯ ОДИН РАЗ, В МЕНЮ (спринт 17) ─────────────────
## Жалоба: «первый клик по START только переключает системный курсор на
## игровой». Курсор ставился в Main._ready, то есть уже ПОСЛЕ старта; меню
## жило с системной стрелкой. Теперь один статический вход, зовут и меню
## (в _ready), и партия. Повторный вызов — бесплатный (флаг)
static var cursor_installed: bool = false

static func install_cursor() -> void:
	var tex := cursor(1)
	if tex == null:
		return
	Input.set_custom_mouse_cursor(tex, Input.CURSOR_ARROW, cursor_hotspot(1))
	var hand := cursor(2)
	if hand != null:
		Input.set_custom_mouse_cursor(hand, Input.CURSOR_POINTING_HAND, cursor_hotspot(2))
	cursor_installed = true

static func cursor_hotspot(index: int = 1) -> Vector2:
	var key := "Cursor_%02d" % index
	if not _hotspots.has(key):
		cursor(index)
	return _hotspots.get(key, Vector2.ZERO)

static func _tip_of(img: Image) -> Vector2:
	if img == null:
		return Vector2.ZERO
	if img.is_compressed():
		img.decompress()
	var w := img.get_width()
	var h := img.get_height()
	for y in range(h):
		for x in range(w):
			if img.get_pixel(x, y).a > 0.02:
				return Vector2(float(x), float(y))
	return Vector2.ZERO

# ─────────────────────────────────────────────────────────────────────────────

## Склеить левую шапку + середину + правую шапку в одну плотную текстуру
static func _composed_base(key: String) -> Texture2D:
	if _cache.has(key):
		return _cache[key]
	var img := _load_image(key)
	if img == null:
		return null

	var left  := _slot_region(img, 0)
	var mid   := _slot_region(img, 2)
	var right := _slot_region(img, 4)
	if left == null or mid == null or right == null:
		# Нестандартная раскладка — отдаём картинку как есть
		var raw := ImageTexture.create_from_image(img)
		_cache[key] = raw
		_caps[key]  = 8
		return raw

	var h: int = maxi(maxi(left.get_height(), mid.get_height()), right.get_height())
	var w: int = left.get_width() + mid.get_width() + right.get_width()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	_blit(out, left,  0)
	_blit(out, mid,   left.get_width())
	_blit(out, right, left.get_width() + mid.get_width())

	var tex := ImageTexture.create_from_image(out)
	_cache[key] = tex
	_caps[key]  = left.get_width()
	return tex

## Заливка: обрезаем прозрачные поля, остаётся сплошная полоса
static func _trimmed_fill(key: String) -> Texture2D:
	if _cache.has(key):
		return _cache[key]
	var img := _load_image(key)
	if img == null:
		return null
	var rect := img.get_used_rect()
	if rect.size.x > 0 and rect.size.y > 0:
		img = img.get_region(rect)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex

## Непрозрачный кусок внутри слота шириной 64 px (слот index)
static func _slot_region(img: Image, index: int) -> Image:
	var x0: int = index * 64
	if x0 + 64 > img.get_width():
		return null
	var slot := img.get_region(Rect2i(x0, 0, 64, img.get_height()))
	var used := slot.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return null
	return slot.get_region(used)

static func _blit(dst: Image, src: Image, x: int) -> void:
	dst.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i(x, 0))

static func _load_image(key: String) -> Image:
	var path := "%s/%s.png" % [DIR, key]
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			var img := tex.get_image()
			if img != null:
				if img.is_compressed():
					if img.decompress() != OK:
						return null
				img.convert(Image.FORMAT_RGBA8)
				return img
	# Запасной путь: PNG без метаданных импорта
	var img2 := Image.new()
	if img2.load(ProjectSettings.globalize_path(path)) == OK:
		img2.convert(Image.FORMAT_RGBA8)
		return img2
	return null

## Материал для полоски здоровья в 3D: билборд, без освещения, поверх спрайтов
static func bar_material(tex: Texture2D, tint: Color, priority: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture          = tex
	m.albedo_color            = tint
	m.shading_mode            = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode          = BaseMaterial3D.BILLBOARD_ENABLED
	m.cull_mode               = BaseMaterial3D.CULL_DISABLED
	m.transparency            = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test           = true      # полоска не тонет в спрайте юнита
	m.render_priority         = priority + 3
	m.texture_filter          = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	return m

# ── ПОЛОСКА ЗДОРОВЬЯ В МИРЕ ИЗ АССЕТОВ menu ui (ТЗ 03.11.2026, п. 2) ──────────
# Шейдер shaders/hp_bar_tex.gdshader режет склеенную основу на три части сам
# (шапки не тянутся, середина ПОВТОРЯЕТСЯ тайлом, а не растягивается), поэтому
# ему нужны числа раскладки в пикселях склеенной текстуры:
#   size  — ширина и высота склеенной основы;
#   cap   — ширина боковой шапки; mid — ширина тайла середины;
#   fill_y0/fill_y1 — строки заливки (заливка лежит в той же 64-px ячейке, что
#     и основа, поэтому её строки берутся по альфе исходника относительно верха
#     основы);
#   inset — отступ желоба от края: от края пропускаются внешняя тёмная обводка,
#     рамка и внутренняя обводка желоба (BigBar — 11 px, SmallBar — 10 px);
#   fill_w — ширина тайла заливки.
static var _layouts: Dictionary = {}

static func bar_layout(base_key: String, fill_key: String) -> Dictionary:
	var k: String = base_key + "|" + fill_key
	if _layouts.has(k):
		return _layouts[k]
	var out: Dictionary = {}
	var base_img := _load_image(base_key)
	var fill_img := _load_image(fill_key)
	var base_tex := _composed_base(base_key)
	if base_img == null or fill_img == null or base_tex == null:
		_layouts[k] = out
		return out
	var left := base_img.get_region(Rect2i(0, 0, 64, base_img.get_height()))
	var lu := left.get_used_rect()
	var mid_slot := base_img.get_region(Rect2i(128, 0, 64, base_img.get_height()))
	var mu := mid_slot.get_used_rect()
	var fu := fill_img.get_used_rect()
	var y0: int = lu.position.y
	var fy0: int = fu.position.y - y0
	var fy1: int = fu.end.y - y0
	# Желоб: по средней строке заливки идём от левого края шапки
	var row: int = (fu.position.y + fu.end.y) / 2
	var x: int = lu.position.x
	var xe: int = lu.end.x
	var dark_runs: int = 0
	var in_dark: bool = false
	while x < xe:
		var c: Color = base_img.get_pixel(x, row)
		var d: bool = c.a > 0.5 and c.r < 0.15 and c.g < 0.15 and c.b < 0.25
		if in_dark and not d:
			dark_runs += 1
			if dark_runs >= 2:
				break
		in_dark = d
		x += 1
	var inset: int = x - lu.position.x
	if dark_runs < 2 or inset <= 0 or inset >= lu.size.x + 8:
		inset = lu.size.x / 2
	out = {
		"size": Vector2(base_tex.get_width(), base_tex.get_height()),
		"cap": float(lu.size.x),
		"mid": float(mu.size.x),
		"fill_y0": float(clampi(fy0, 0, base_tex.get_height())),
		"fill_y1": float(clampi(fy1, 0, base_tex.get_height())),
		"inset": float(inset),
		"fill_w": float(fu.size.x),
	}
	_layouts[k] = out
	return out

## Доля высоты основы, которую занимает заливка: по ней высота квада
## выводится из прежней толщины полоски (заливка остаётся той же толщины)
static func bar_fill_share(base_key: String, fill_key: String) -> float:
	var l: Dictionary = bar_layout(base_key, fill_key)
	if l.is_empty():
		return 1.0
	var h: float = (l["size"] as Vector2).y
	return clampf((float(l["fill_y1"]) - float(l["fill_y0"])) / maxf(h, 1.0), 0.05, 1.0)

## Материал стилизованной полоски. per_instance = true — доля жизни едет в
## COLOR.r экземпляра MultiMesh (бойцы); false — в uniform `frac` (постройки,
## материал свой на каждую)
static func styled_bar_material(per_instance: bool, priority: int = 4) -> ShaderMaterial:
	var l: Dictionary = bar_layout("BigBar_Base", "BigBar_Fill")
	if l.is_empty():
		return null
	var m := ShaderMaterial.new()
	m.shader = _bar_shader(not per_instance)
	m.set_shader_parameter("base_tex", _composed_base("BigBar_Base"))
	m.set_shader_parameter("fill_tex", _trimmed_fill("BigBar_Fill"))
	m.set_shader_parameter("base_px", l["size"])
	m.set_shader_parameter("cap_px", l["cap"])
	m.set_shader_parameter("mid_px", l["mid"])
	m.set_shader_parameter("fill_y", Vector2(l["fill_y0"], l["fill_y1"]))
	m.set_shader_parameter("inset_px", l["inset"])
	m.set_shader_parameter("fill_px", l["fill_w"])
	m.set_shader_parameter("per_instance", 1.0 if per_instance else 0.0)
	m.set_shader_parameter("frac", 1.0)
	m.render_priority = priority
	return m

static var _bar_shaders: Dictionary = {}

## Шейдер полоски; no_depth = true — вариант без теста глубины (постройки:
## полоска над крышей не должна прятаться за кронами и крышей)
static func _bar_shader(no_depth: bool) -> Shader:
	if _bar_shaders.has(no_depth):
		return _bar_shaders[no_depth]
	var base: Shader = load("res://shaders/hp_bar_tex.gdshader")
	var sh: Shader = base
	if no_depth:
		sh = Shader.new()
		sh.code = base.code.replace("render_mode unshaded, cull_disabled, depth_draw_never;",
			"render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled;")
	_bar_shaders[no_depth] = sh
	return sh

## ── ПОЛОСКИ ПАНЕЛИ ИНТЕРФЕЙСА ИЗ АССЕТОВ (ТЗ 03.11.2026, п. 2) ─────────────
## [фон, заливка] для ProgressBar: рамка SmallBar_Base (или BigBar_Base) и
## заливка SmallBar_Fill. Рамка ЗАРАНЕЕ ужата до высоты полоски по ближайшему
## пикселю: у StyleBoxTexture поля 9-slice задаются в пикселях текстуры и не
## масштабируются, и шапки натуральной ширины на полоске в 8 px стояли бы
## сплющенными. Заливка ложится в желоб рамки отрицательными expand_margin.
## Пусто — ассетов нет (стенд без импорта), остаются прежние StyleBoxFlat
static func hud_bar_styles(h: int, big: bool = false) -> Array:
	var bk: String = "BigBar_Base" if big else "SmallBar_Base"
	var fk: String = "BigBar_Fill" if big else "SmallBar_Fill"
	var key: String = "hudbar|%s|%d" % [bk, h]
	if _cache.has(key):
		return _cache[key]
	var base := _composed_base(bk)
	var fill := _trimmed_fill(fk)
	var l: Dictionary = bar_layout(bk, fk)
	if base == null or fill == null or l.is_empty() or h < 2:
		return []
	var img: Image = base.get_image()
	var k: float = float(h) / float(img.get_height())
	var w: int = maxi(int(round(float(img.get_width()) * k)), 8)
	img.resize(w, h, Image.INTERPOLATE_NEAREST)
	var bg := StyleBoxTexture.new()
	bg.texture = ImageTexture.create_from_image(img)
	var cap: int = clampi(int(round(float(_caps.get(bk, 8)) * k)), 1, w / 2 - 1)
	bg.texture_margin_left = cap
	bg.texture_margin_right = cap
	bg.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	# Заливка — БЕЛАЯ маска по яркости ассета: полоска подкрашивается
	# modulate_color под свой смысл (красный ассет умножением не перекрасить)
	var fimg: Image = fill.get_image()
	fimg.convert(Image.FORMAT_RGBA8)
	for yy in range(fimg.get_height()):
		for xx in range(fimg.get_width()):
			var c: Color = fimg.get_pixel(xx, yy)
			var v: float = maxf(c.r, maxf(c.g, c.b))
			fimg.set_pixel(xx, yy, Color(v, v, v, c.a))
	var fs := StyleBoxTexture.new()
	fs.texture = ImageTexture.create_from_image(fimg)
	fs.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	var fy0: float = floorf(float(l["fill_y0"]) * k)
	var fy1: float = ceilf(float(l["fill_y1"]) * k)
	if fy1 - fy0 < 1.0:
		fy1 = fy0 + 1.0
	var ins: float = maxf(round(float(l["inset"]) * k), 1.0)
	fs.expand_margin_top = -fy0
	fs.expand_margin_bottom = -(float(h) - fy1)
	fs.expand_margin_left = -ins
	fs.expand_margin_right = -ins
	var out: Array = [bg, fs]
	_cache[key] = out
	return out
