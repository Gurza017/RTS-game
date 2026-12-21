extends MeshInstance3D
## ═══════════════════════════════════════════════════════════════════════════
## ЗНАМЯ ВЕТЕРАНСТВА НА КОПЬЕ ЗНАМЕНОСЦА
## ═══════════════════════════════════════════════════════════════════════════
## ЗНАМЯ — ПРЕДМЕТ В РУКАХ КОНКРЕТНОГО БОЙЦА, а не метка над отрядом, и это
## главное, что стоит понимать про этот узел: у знамени есть носитель, и когда
## носитель гибнет, знамя переходит к соседу, а когда гибнет последний —
## падает на землю (см. GameManager).
##
## ── ПОЧЕМУ УЗЕЛ В МИРЕ, А НЕ РЕБЁНОК БОЙЦА ─────────────────────────────────
## Ребёнком было бы дешевле: ездил бы сам, без единой строчки в кадре. Но боец
## ЛОГИЧЕСКИ стоит не там, где НАРИСОВАН: между физическими шагами картинка
## сглаживается (Unit.draw_position), и ребёнок узла ехал бы по логической
## точке, а спрайт — по сглаженной. Ровно на этом уже обжигались жёлтые кольца
## выделения: «кольца отставали от бойцов» (см. CLAUDE.md). Поэтому знамя —
## узел мира, а точку ему каждый кадр даёт draw_position() знаменосца.
##
## ── ЦЕНА ───────────────────────────────────────────────────────────────────
## Один узел на ОТРЯД и один вызов отрисовки: квад с текстурой. Процедурная
## геометрия обошлась бы вдвое дороже — кант и заливка это две поверхности.
##
## Файл намеренно без class_name: подключается через preload.

const _BannerArt := preload("res://scripts/BannerArt.gd")
const _BBUtil    := preload("res://scripts/BillboardUtil.gd")
const _UCfgS     := preload("res://scripts/unit_stats_config.gd")
const _Opt       := preload("res://scripts/perf_config.gd")

## ── МИРОВОЙ РАЗМЕР ОДНОГО ПИКСЕЛЯ КАРТИНКИ ─────────────────────────────────
## Отсюда и только отсюда берётся масштаб знамени: холст BannerArt задаёт
## ПРОПОРЦИИ, это число — РАЗМЕР. При холсте 80×160 знамя выходит 0.73 м в
## ширину и 1.46 м в высоту.
##
## ПОДБИРАЕТСЯ ГЛАЗОМ НА ОКОННОМ СТЕНДЕ (qa_banner), и иначе не выйдет: на
## экране высота домножается ещё и на компенсацию наклона камеры
## (BillboardUtil.V_STRETCH ≈ 1.41), поэтому «сколько метров» и «сколько
## пикселей рядом с копейщиком» — разные вопросы. Первый подбор дал 0.011, и
## знамя вышло на четверть выше копий: пика знаменосца читалась не как пика, а
## как мачта
const PIXEL_SIZE := 0.0091

## Высота ЦЕНТРА квада над грунтом.
##
## ── ПОДНЯТО С 1.34 ПО ЗАКАЗУ ВЛАДЕЛЬЦА ────────────────────────
## Жалоба со скриншотом: «красный флажок отряда утоплен в текстуры
## моделек». Виновата НЕ высота сама по себе, а ГУСТОТА СТРОЯ: число
## подбиралось на оконном стенде (qa_banner), а там стоит редкая шеренга.
## В партии же знаменосец стоит в [ряд 0, колонка 0], то есть ВПЕРЕДИ
## шестидесяти человек, а камера смотрит под 45°: спрайты ЗАДНИХ шеренг
## рисуются НА ЭКРАНЕ выше знаменосца и закрывают его полотнище.
##
## МЕТРЫ ЗДЕСЬ НЕ РАВНЫ ПИКСЕЛЯМ: высота на экране домножается ещё
## и на компенсацию наклона камеры (BillboardUtil.V_STRETCH ≈ 1.41), поэтому
## прибавка в 0.36 м даёт около полуметра на экране — ровно голову
## второй шеренги. ВЫШЕ ПОДНИМАТЬ НЕЛЬЗЯ: знамя оторвётся от древка
## в руке и поплывёт над отрядом отдельной меткой, а это уже другая сущность
const CENTER_Y := 1.70

## ── СМЕЩЕНИЕ ЗНАМЕНИ ОТ ЦЕНТРА БОЙЦА, МЕТРЫ ────────────────────────────────
## Древко нарисовано у левого края холста, а холст многократно шире древка:
## центр КВАДА и центр ДРЕВКА — разные точки, и без сдвига знамя висело бы
## сбоку от знаменосца. Сдвиг ставит древко на бойца, а полотнище уводит вправо,
## как оно и висит на пике.
##
## ЧИСЛО ВЫВОДИТСЯ ИЗ ХОЛСТА, А НЕ ПОДБИРАЕТСЯ. Холст расширялся уже дважды
## (полотнища росли по заказу владельца), и зашитая константа каждый раз
## оставляла знамя висеть мимо бойца
static var POLE_OFFSET_X: float = _BannerArt.pole_offset_px() * PIXEL_SIZE

## ── ШТАНДАРТ ЭЛИТЫ — В ПОЛТОРА РАЗА КРУПНЕЕ (ТЗ 13.10.2026, письмо 7) ──────
## Бордовый штандарт (BannerArt.elite_texture, ТЗ 22.10.2026) выдаётся только
## отряду, которому игрок САМ дал элитный статус (GameManager.squad_elite), и
## рисуется на +50 % к обычному знамени: тот же холст, тот же PIXEL_SIZE,
## квад × 1.5; само полотнище на холсте на 20 % крупнее прежнего штандарта.
## Растёт ВСЁ полотно с древком, поэтому сдвиг древка от центра квада и
## высота центра над землёй считаются от ФАКТИЧЕСКОГО размера (pole_offset,
## _center_y), а не от статических чисел
const ELITE_SCALE := 1.5

## Уровень, под который построено знамя. По нему GameManager видит, что отряд
## подрос, и перестраивает картинку, не создавая узел заново
var shown_level: int = 0

## Построено ли знамя как штандарт элиты (см. ELITE_SCALE). GameManager
## сравнивает с GameManager.squad_elite и перестраивает картинку на смене
var shown_elite: bool = false
## Уровень элиты (римская цифра на штандарте), под который построено знамя
var shown_elite_lvl: int = 0

## Сдвиг древка от центра квада и высота центра — под ТЕКУЩИЙ размер квада
## (у штандарта элиты они в полтора раза больше статических)
var pole_offset: float = POLE_OFFSET_X
var _center_y: float = CENTER_Y

## ── БЕЛЫЙ ФЛАГ — ЭТО СОСТОЯНИЕ ЭТОГО ЖЕ УЗЛА, А НЕ ВТОРОЙ УЗЕЛ ─────────────
## ЖАЛОБА ВЛАДЕЛЬЦА СО СКРИНШОТОМ: у копейщика с красным вымпелом ветерана
## поверх вырастал ВТОРОЙ флагшток с белым полотнищем — «юнит с двумя флагами».
## Так и было по построению: знамя ветеранства висело на знаменосце, а белый
## флаг паники заводился ОТДЕЛЬНЫМ узлом над центром отряда, и оба узла
## сходились на экране в одну точку.
##
## Теперь у отряда РОВНО ОДИН узел флага, а бой это или сдача — вопрос ЛЕНТЫ.
## Признак хранится здесь же, рядом с уровнем, и по той же причине: чтобы
## GameManager мог решить «картинку надо перестроить» одним сравнением, не
## пересобирая квад каждый кадр
var shown_white: bool = false

## Знамя орды — рваные «язычки» (BannerArt.goblin_tongue_texture), а не
## аккуратный вымпел с лычками (ТЗ 20.10.2026, блок 8)
var shown_goblin: bool = false
## Ступень престижа легенды — хвост под золотым флагом (ТЗ 28.10.2026)
var shown_flags: int = 0
## Знамя полководца орды — язычки с цифрой и синим хвостом (ТЗ 28.10.2026)
var shown_boss: bool = false
## Цвет стороны людей (ТЗ 31.10.2026): 1 — красный ИИ, красное поле
var shown_side: int = 0
## Отряд, чьё это знамя (клик по знамени выбирает отряд — ТЗ 31.10.2026)
var squad_id: int = 0

## ── ЗНАМЯ ОРДЫ КРУПНЕЕ (ТЗ 25.10.2026, блок 3) ─────────────────────────────
## Гоблин в SIZE_SCALE раз крупнее человека, а лоскуты висели людского
## размера и терялись над толпой. Квад × GOBLIN_SCALE — как у штандарта элиты
const GOBLIN_SCALE := 1.45
## Золотой квадрат легендарных с хвостом престижа (ТЗ 25.10.2026)
const LEGEND_SCALE := 1.3

## ── КАРТИНКА ЗНАМЕНИ — ОДНО РЕШЕНИЕ ДЛЯ ВСЕХ ПОТРЕБИТЕЛЕЙ ──────────────────
## Живое знамя (build) и упавшее (GameManager._lay_fallen_banner) обязаны
## выглядеть одинаково (шапка BannerArt), поэтому выбор ленты, масштаба и
## сдвига древка — здесь, один раз: [текстура, множитель квада, сдвиг древка
## в метрах при k = 1 (−1 — как у вымпела)].
##   орда            → зелёные язычки × GOBLIN_SCALE (белые — в панике);
##   легендарные     → чистый золотой квадрат × LEGEND_SCALE, под ним хвост
##                     престижа легенды (flags: красный 1-3 → синий 1-3);
##   элита не-легенда → бордовый штандарт × ELITE_SCALE (как было);
##   прочие          → вымпел шкалы
## side — цвет стороны людей (BannerArt.side_of: 0 игрок, 1 красный ИИ)
static func spec(level: int, elite: bool, goblin: bool, elite_lvl: int,
		flags: int = 0, white: bool = false, boss: bool = false, side: int = 0) -> Array:
	var lvl: int = maxi(level, 1)
	# Полководец орды: язычки + цифра + синий хвост (ТЗ 28.10.2026); в
	# панике — тот же белый флаг орды
	# Рваный штандарт орды висит по оси древка, как бордовый (ТЗ 29.10.2026)
	var rag_off: float = _BannerArt.elite_pole_offset_px() * PIXEL_SIZE
	if boss and goblin and not white:
		return [_BannerArt.boss_texture(level), GOBLIN_SCALE * BOSS_SCALE, -1.0]
	if goblin:
		var legend_g: bool = lvl >= _UCfgS.VET_BANNER_TIERS.size()
		return [_BannerArt.goblin_tongue_texture(lvl, white, flags), GOBLIN_SCALE,
			rag_off if legend_g else -1.0]
	if white:
		return [_BannerArt.white_flag_texture(), 1.0, -1.0]
	# ── ШТАНДАРТ СТАРШЕ ЗОЛОТА (ТЗ 29.10.2026) ──────────────────────────────
	# Легендарному отряду выдали штандарт за общий опыт — золотой квадрат
	# сменяется бордовым штандартом. Лычки на жёлтом пятаке — уровень
	# ШТАНДАРТА (1-3 красные, 4-6 синие), а не ранг убийств: общий опыт и
	# личный не смешиваются. Прежде проверка легенды стояла выше, и выдача
	# легенде на картинке не меняла ничего
	if elite and _Opt.standard_squad:
		return [_BannerArt.elite_texture(elite_lvl, level, side), ELITE_SCALE,
			_BannerArt.elite_pole_offset_px() * PIXEL_SIZE]
	if lvl >= _UCfgS.VET_BANNER_TIERS.size():
		# Чистый золотой квадрат; хвост престижа — по flags; бордового
		# мини-флажка штандарта под золотом больше нет (ТЗ 28.10.2026)
		return [_BannerArt.legend_texture(flags, side), LEGEND_SCALE, -1.0]
	if elite:
		return [_BannerArt.elite_texture(elite_lvl, level, side), ELITE_SCALE,
			_BannerArt.elite_pole_offset_px() * PIXEL_SIZE]
	return [_BannerArt.texture_for(lvl, side), 1.0, -1.0]

## Знамя полководца крупнее язычков орды ещё на столько (ТЗ 28.10.2026)
const BOSS_SCALE := 1.2

static func create(level: int, elite: bool = false, goblin: bool = false,
		elite_lvl: int = 1, flags: int = 0, boss: bool = false, side: int = 0) -> MeshInstance3D:
	var root := MeshInstance3D.new()
	root.set_script(load("res://scripts/SquadBanner.gd"))
	root.name = "SquadBanner"
	root.build(level, elite, goblin, elite_lvl, flags, boss, side)
	return root

## elite — индивидуальное звание отряда: красный штандарт × ELITE_SCALE вместо
## вымпела общего ветеранства (ТЗ 13.10.2026, письмо 7)
## elite_lvl — уровень элиты (римская цифра), level — общее ветеранство:
## у штандарта элиты оно рисуется лычками внизу полотнища (ТЗ 22.10.2026)
## flags — ступень престижа легенды, хвост под золотом (ТЗ 28.10.2026)
func build(level: int, elite: bool = false, goblin: bool = false, elite_lvl: int = 1,
		flags: int = 0, boss: bool = false, side: int = 0) -> void:
	_gar.clear()
	shown_side = side
	shown_level = maxi(level, 1)
	shown_white = false
	shown_elite = elite
	shown_elite_lvl = elite_lvl if elite else 0
	shown_flags = flags
	shown_boss = boss
	# Присваивание, а не «только взвести»: орда, подобравшая реликвию, носит
	# штандарт вместо язычков (GameManager.refresh_squad_banner), и признак
	# обязан сниматься
	shown_goblin = goblin
	var sp: Array = spec(shown_level, elite, shown_goblin, elite_lvl, flags, false, boss, side)
	build_texture(sp[0], float(sp[1]), float(sp[2]))

## ── ПОКАЗАТЬ БЕЛОЕ ПОЛОТНИЩЕ ВМЕСТО БОЕВОГО ────────────────────────────────
## `level` запоминается даже у отряда БЕЗ звания (там он ноль): по нему знамя
## вернётся в боевой вид, когда паника спадёт, — а у новобранца «вернуться»
## означает «исчезнуть», и это решает GameManager.
## У ОРДЫ БЕЛЕЕТ ЕЁ ЖЕ ФЛАГ (ТЗ 25.10.2026): те же язычки, белая ткань —
## а не людской белый вымпел
func show_white(level: int, goblin: bool = false) -> void:
	_gar.clear()
	shown_level = level
	if goblin:
		shown_goblin = true
	if shown_white and mesh != null:
		return
	shown_white = true
	var sp: Array = spec(level, false, shown_goblin, 0, 0, true)
	build_texture(sp[0], float(sp[1]), float(sp[2]))

## ── ГИРЛЯНДА ПАНИКИ (ТЗ 22.11.2026, п. Б2, ручка panic_garland) ───────────
## Два готовых квада — боевой и белый; StateMarkers переключает их в такт
## мигающего «!». [квад, сдвиг древка, высота центра] × 2
var _gar: Array = []
func garland_on() -> bool:
	return _gar.size() == 2

func garland_prepare(level: int, elite: bool, goblin: bool, elite_lvl: int,
		flags: int, boss: bool, side: int) -> void:
	var lvl: int = maxi(level, 1)
	var sp: Array = spec(lvl, elite, goblin, elite_lvl, flags, false, boss, side)
	build_texture(sp[0], float(sp[1]), float(sp[2]))
	var norm: Array = [mesh, pole_offset, _center_y]
	var spw: Array = spec(lvl, false, goblin, 0, 0, true)
	build_texture(spw[0], float(spw[1]), float(spw[2]))
	var wht: Array = [mesh, pole_offset, _center_y]
	_gar = [norm, wht]
	shown_level = level
	shown_goblin = goblin
	shown_white = true    # по концу паники refresh_squad_banner перестроит знамя

## ПЛАВНЫЙ ПЕРЕЛИВ (ТЗ 22.11.2026, п. 6, ручка panic_garland_smooth): квад
## боевой, белый подмешивается шейдером долей w (0 — цвет стороны, 1 — белый).
## Перевод UV боевого квада в UV белого — по их размерам и сдвигам древка/центра
func garland_mix(w: float) -> void:
	if _gar.size() != 2:
		return
	var n: Array = _gar[0]
	var b: Array = _gar[1]
	var qn: QuadMesh = n[0] as QuadMesh
	var qw: QuadMesh = b[0] as QuadMesh
	if qn == null or qw == null:
		return
	if mesh != qn:
		mesh = qn
		pole_offset = float(n[1])
		_center_y = float(n[2])
		still_ok = false
	var mn: ShaderMaterial = qn.material as ShaderMaterial
	var mw: ShaderMaterial = qw.material as ShaderMaterial
	if mn == null or mw == null:
		return
	if mn.get_shader_parameter("mix_tex") == null:
		var sn: Vector2 = qn.size
		var sw: Vector2 = qw.size
		var sx: float = sn.x / sw.x
		var ox: float = (-0.5 * sn.x + float(n[1]) - float(b[1])) / sw.x + 0.5
		# UV.y растёт вниз, мировая высота — вверх
		var sy: float = sn.y / sw.y
		var oy: float = 0.5 - (0.5 * sn.y + float(n[2]) - float(b[2])) / sw.y
		mn.set_shader_parameter("mix_tex", mw.get_shader_parameter("albedo_tex"))
		mn.set_shader_parameter("mix_uv", Vector4(sx, ox, sy, oy))
		var fw: Variant = mw.get_shader_parameter("frame_count")
		mn.set_shader_parameter("mix_frames", 1.0 if fw == null else float(fw))
	mn.set_shader_parameter("mix_amt", clampf(w, 0.0, 1.0))

func garland_set(white_now: bool) -> void:
	if _gar.size() != 2:
		return
	var e: Array = _gar[1] if white_now else _gar[0]
	mesh = e[0]
	pole_offset = float(e[1])
	_center_y = float(e[2])
	still_ok = false

## Собрать квад под ГОТОВУЮ ленту. Вынесено из build() ради белого флага
## паники: у него нет уровня, а всё остальное — размер, ветровой материал,
## отключённая тень — обязано совпадать со знаменем до строчки
## k — множитель размера квада (штандарт элиты: ELITE_SCALE); сдвиг древка и
## высота центра едут за ним: низ древка остаётся на той же высоте над землёй
## pole_off — сдвиг древка от центра холста в метрах при k = 1 (у штандарта
## элиты древко стоит правее, см. BannerArt.ELITE_POLE_X); < 0 — как у вымпела
func build_texture(tex: Texture2D, k: float = 1.0, pole_off: float = -1.0) -> void:
	if tex == null:
		mesh = null
		return
	var sz: Vector2 = tex.get_size()
	var quad := QuadMesh.new()
	quad.size = Vector2(sz.x * PIXEL_SIZE * k, sz.y * PIXEL_SIZE * k)
	pole_offset = (POLE_OFFSET_X if pole_off < 0.0 else pole_off) * k
	# Центр поднимается на половину прибавки высоты: нижний край квада (низ
	# древка в руке знаменосца) стоит там же, где у обычного знамени
	var base_h: float = float(_BannerArt.H) * PIXEL_SIZE
	_center_y = CENTER_Y + (quad.size.y - base_h) * 0.5
	still_ok = false
	# ── МАТЕРИАЛ ВЕТРА, А НЕ НЕПОДВИЖНЫЙ ───────────────────────────────────
	# Тот же шейдер, что у растительности (cyl_billboard): доворот к камере,
	# компенсация наклона камеры (V_STRETCH) и срез альфы — всё уже есть, и
	# всё нужно знамени ровно в том же виде, что и кусту.
	#
	# ИМЕННО ВЕТРОВОЙ: он гнёт квад у ВЕРХА, оставляя низ на месте, — то есть
	# полотнище колышется, а древко стоит. Для флага это буквально то, что надо,
	# и стоит оно ноль: изгиб считает тот же шейдер, что и так рисует квад.
	# Фаза и темп у каждого знамени свои, поэтому знамёна соседних отрядов не
	# машут в один такт (та же оговорка, что у кустов и у дыма хижин)
	quad.material = _BBUtil.make_wind_material(tex)
	mesh = quad
	cloth_rect = cloth_rect_of(tex)
	# Тени знамя не отбрасывает: тень тут рисует отдельный слой у бойцов, а
	# честная тень от полотнища на траве потребовала бы прохода теней для
	# прозрачного квада — цена, которой этой декорации не полагается
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## ── ПОЛОТНИЩЕ НА ХОЛСТЕ (ТЗ 27.11.2026, ручка banner_click_cloth) ───────────
## Доля квада (0..1, от левого верхнего угла), занятая ПОЛОТНИЩЕМ: строки
## холста, где непрозрачных точек больше, чем у древка. Клик по знамени ловил
## верхние 60 % квада во всю ширину — у узкого «ласточкина хвоста» это 4/5
## пустоты, и клик по бойцу за знаменем выбирал чужой отряд
var cloth_rect := Rect2(0.0, 0.0, 1.0, 0.6)
static var _cloth_cache: Dictionary = {}
const CLOTH_ROW_MIN := 10

static func cloth_rect_of(tex: Texture2D) -> Rect2:
	var fallback := Rect2(0.0, 0.0, 1.0, 0.6)
	if tex == null:
		return fallback
	var key: int = tex.get_instance_id()
	var cv: Variant = _cloth_cache.get(key)
	if cv != null:
		return cv
	var out: Rect2 = fallback
	var img: Image = tex.get_image()
	if img != null and not img.is_empty() and img.get_width() <= 256:
		if img.is_compressed():
			img = img.duplicate()
			img.decompress()
		var w: int = img.get_width()
		var h: int = img.get_height()
		var x0: int = w
		var x1: int = -1
		var y0: int = h
		var y1: int = -1
		for y in range(h):
			var n: int = 0
			var rx0: int = w
			var rx1: int = -1
			for x in range(w):
				if img.get_pixel(x, y).a > 0.5:
					n += 1
					rx0 = mini(rx0, x)
					rx1 = x
			if n >= CLOTH_ROW_MIN:
				x0 = mini(x0, rx0)
				x1 = maxi(x1, rx1)
				y0 = mini(y0, y)
				y1 = y
		if x1 >= 0:
			var pad: float = 3.0
			out = Rect2(maxf(float(x0) - pad, 0.0) / float(w), maxf(float(y0) - pad, 0.0) / float(h), 0.0, 0.0)
			out.end = Vector2(minf(float(x1) + 1.0 + pad, float(w)) / float(w), minf(float(y1) + 1.0 + pad, float(h)) / float(h))
	_cloth_cache[key] = out
	return out

## Поставить знамя над знаменосцем. Точка — НАРИСОВАННАЯ (см. шапку)
## Память прохода знамён (GameManager._update_squad_banners, banner_still_skip):
## носитель и его логическая точка на прошлой расстановке; still_ok — картинка
## тогда уже догнала точку, и повторять расстановку незачем
var still_id: int = 0
var still_x: float = INF
var still_z: float = INF
var still_ok: bool = false
## Знамя в покое: скрыто либо носитель стоит — проход смотрит его реже
var still_rest: bool = false

func place_at(draw_pos: Vector3, ground_y: float) -> void:
	global_position = Vector3(draw_pos.x + pole_offset,
		ground_y + _center_y, draw_pos.z)
