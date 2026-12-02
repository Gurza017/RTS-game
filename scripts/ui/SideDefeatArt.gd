extends Control
## ═══════════════════════════════════════════════════════════════════════════
## ИЛЛЮСТРАЦИЯ ОКНА «<ЦВЕТ> ИГРОК РАЗБИТ» / «ОРДА РАЗБИТА» (ТЗ 24.11.2026, п. 6)
## ═══════════════════════════════════════════════════════════════════════════
## Было: одна готовая картинка assets/ui/red_defeated.png (tools/
## make_red_defeat_art.py) — всегда красный замок и синие копейщики, с
## нарисованными треугольниками вместо огня, хотя цвет противника и игрока
## выбирается в настройках. Стало: сцена СОБИРАЕТСЯ ЗДЕСЬ из настоящих
## спрайтов игры под цвета партии:
##   • проигравший (GameManager.color_of): горящий замок своего цвета, руины
##     башни (Tower_Destroyed), павшие копейщики/мечники/лучники его цвета,
##     брошенные копья и ЛЕЖАЩИЕ на земле вымпелы его цвета; у орды — горящие
##     хижины, пепелище и павшие гоблины/кабаньи всадники;
##   • победитель — отряд копейщиков цвета игрока со знаменем;
##   • огонь — листы Fire_01..03, дым — Dust_01 пепельным тоном (те же, что у
##     GroundFX на подбитых постройках), анимированы и на паузе.
## Всё — в базовой системе 960×400, вписанной в размер узла; фильтр nearest.
## Файл без class_name — подключается через preload.

const _GS := preload("res://scripts/game_settings.gd")

const BASE := Vector2(960.0, 400.0)
const RACE := "humans"
const FX_DIR := "res://assets/environment/resources/Tools/"
const GOB_DIR := "res://assets/factions/Goblin/"
const HUT_SPRITE := "res://assets/factions/Goblin/Goblins building/Goblin Hut.png"
const FIRE_FPS := 11.0
const FIRE_LAYERS := 3
const SMOKE_LIFE := 4.2
## Лежащие вымпелы проигравшего: угол древка каждого, рад
const FLAGS_DOWN := [-0.55, 0.95, 2.6]
const SMOKE_TINT := Color(0.22, 0.20, 0.19)

## Род, имя прилагательного в именительном и родительном падеже
const COLOR_NAMES := {
	"Red":    ["Красный", "красного"],
	"Yellow": ["Жёлтый", "жёлтого"],
	"Purple": ["Фиолетовый", "фиолетового"],
	"Black":  ["Чёрный", "чёрного"],
	"Blue":   ["Синий", "синего"],
}

var loser_goblin: bool = false
var loser_color: String = "Red"
var winner_color: String = "Blue"

var _t: float = 0.0
var _redraw_acc: float = 0.0
var _bg: Texture2D = null
var _fire: Array = []         ## [Texture2D, кадров]
var _smoke_tex: Texture2D = null
var _bld: Array = []          ## {tex, src, pos, k, rot, mod}
var _fires: Array = []        ## {pos, k, sheet, phase}
var _smokes: Array = []       ## {pos, phase, drift}
var _items: Array = []        ## наземные предметы, сортированы по y
var _rng := RandomNumberGenerator.new()

## Заголовок окна для разбитой стороны
static func title_for(goblin: bool, color: String) -> String:
	if goblin:
		return "Орда гоблинов разбита"
	return "%s игрок разбит" % String(_names(color)[0])

## Строка разрушений; rest — кто остался на карте («» — никого)
static func message_for(goblin: bool, color: String, rest: String) -> String:
	var s: String
	if goblin:
		s = "Лагерь и все отряды орды гоблинов уничтожены."
	else:
		s = "Армия и все постройки %s уничтожены." % String(_names(color)[1])
	if rest != "":
		s += "\nИгра продолжается: на карте ещё %s." % rest
	return s

## «жёлтый игрок» — для строки «на карте ещё …»
static func side_phrase(color: String) -> String:
	return "%s игрок" % String(_names(color)[0]).to_lower()

static func _names(color: String) -> Array:
	return COLOR_NAMES.get(_GS.normalize_color(color), ["Красный", "красного"])

func setup(goblin: bool, loser_col: String, winner_col: String) -> void:
	loser_goblin = goblin
	loser_color = _GS.normalize_color(loser_col)
	winner_color = _GS.normalize_color(winner_col)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 2411 + (7 if goblin else 0)
	_fire = []
	for f in [["Fire_01.png", 8], ["Fire_02.png", 10], ["Fire_03.png", 12]]:
		var tx: Texture2D = _tex(FX_DIR + String(f[0]))
		if tx != null:
			_fire.append([tx, int(f[1])])
	_smoke_tex = _tex(FX_DIR + "Dust_01.png")
	_bg = _make_background()
	_bld.clear()
	_fires.clear()
	_smokes.clear()
	_items.clear()
	if goblin:
		_layout_goblin()
	else:
		_layout_human()
	_layout_field()
	_layout_winners()
	_items.sort_custom(func(a, b): return float(a["y"]) < float(b["y"]))
	queue_redraw()

func _tex(path: String) -> Texture2D:
	if path == "" or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D

func _unit_sheet(color: String, unit_id: String, file: String) -> Texture2D:
	return _tex(_GS.unit_folder(RACE, color, unit_id) + "/" + file)

# ─── фон: поле, вытоптанная земля, дымное небо (полразмера, nearest) ────────
func _make_background() -> Texture2D:
	var w := int(BASE.x * 0.5)
	var h := int(BASE.y * 0.5)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var top := Color8(92, 128, 70)
	var bot := Color8(58, 94, 44)
	var mud: Array = []
	for _i in range(28):
		mud.append([Vector2(_rng.randf_range(60, w - 30), _rng.randf_range(85, h - 10)),
			_rng.randf_range(15, 40), _rng.randf_range(4, 10)])
	for y in range(h):
		var t := float(y) / float(h)
		var c := top.lerp(bot, t)
		var sky_a := clampf(1.0 - float(y) / 55.0, 0.0, 1.0) * 0.6
		for x in range(w):
			var n := _rng.randf_range(-0.025, 0.025)
			var px := Color(c.r + n, c.g + n, c.b + n)
			for m in mud:
				var d: Vector2 = (Vector2(x, y) - (m[0] as Vector2)) / Vector2(float(m[1]), float(m[2]))
				if d.length_squared() < 1.0:
					px = Color8(104, 88, 58).lerp(px, 0.25 * d.length_squared())
					break
			if sky_a > 0.0:
				px = px.lerp(Color8(54, 44, 40), sky_a)
			img.set_pixel(x, y, px)
	return ImageTexture.create_from_image(img)

# ─── постройки проигравшего ─────────────────────────────────────────────────
func _add_bld(tex: Texture2D, src: Rect2, foot: Vector2, k: float, rot: float, mod: Color) -> void:
	if tex == null:
		return
	if src.size == Vector2.ZERO:
		src = Rect2(Vector2.ZERO, tex.get_size())
	_bld.append({"tex": tex, "src": src, "foot": foot, "k": k, "rot": rot, "mod": mod})

func _add_fire(p: Vector2, k: float) -> void:
	if _fire.is_empty():
		return
	_fires.append({"pos": p, "k": k, "sheet": _rng.randi() % _fire.size(),
		"phase": _rng.randf_range(0.0, 10.0)})

func _add_smoke(p: Vector2, n: int) -> void:
	for i in range(n):
		_smokes.append({"pos": p + Vector2(_rng.randf_range(-12, 12), 0),
			"phase": float(i) / float(n) * SMOKE_LIFE, "drift": _rng.randf_range(14, 34)})

func _layout_human() -> void:
	var burnt := Color(0.84, 0.81, 0.78)
	var castle: Texture2D = _tex(_GS.building_sprite(RACE, loser_color, "castle"))
	# Замок справа: низ рисунка на y 318, догорает и чуть осел
	var cfoot := Vector2(800, 322)
	_add_bld(castle, Rect2(), cfoot, 1.08, -0.05, burnt)
	var ruin: Texture2D = _tex(_GS.ruin_sprite(RACE, "tower"))
	_add_bld(ruin, Rect2(), Vector2(566, 306), 1.25, 0.0, Color(0.85, 0.80, 0.78))
	var hruin: Texture2D = _tex(_GS.ruin_sprite(RACE, "house"))
	_add_bld(hruin, Rect2(), Vector2(930, 372), 0.75, 0.0, Color(0.85, 0.80, 0.78))
	# Огонь по стенам и крыше замка, на руинах — догорает
	for p in [Vector2(712, 232), Vector2(800, 128), Vector2(872, 190), Vector2(905, 262),
			Vector2(752, 172)]:
		_add_fire(p, _rng.randf_range(1.3, 1.8))
	# Один очаг — по центру руин башни (ТЗ 25.11.2026, п. 6: огня на земле нет)
	_add_fire(Vector2(566, 268), 1.3)
	_add_smoke(Vector2(790, 120), 7)
	_add_smoke(Vector2(720, 170), 5)
	_add_smoke(Vector2(568, 215), 5)

func _layout_goblin() -> void:
	var burnt := Color(0.84, 0.81, 0.78)
	var hut: Texture2D = _tex(HUT_SPRITE)
	var src := Rect2(0, 0, 256, 256)
	_add_bld(hut, src, Vector2(820, 300), 1.05, -0.04, burnt)
	_add_bld(hut, src, Vector2(640, 268), 0.8, 0.05, burnt)
	var hruin: Texture2D = _tex(_GS.ruin_sprite(RACE, "house"))
	_add_bld(hruin, Rect2(), Vector2(900, 362), 0.85, 0.0, Color(0.85, 0.80, 0.78))
	for p in [Vector2(770, 200), Vector2(830, 160), Vector2(880, 215), Vector2(800, 250),
			Vector2(620, 205), Vector2(660, 180), Vector2(915, 325)]:
		_add_fire(p, _rng.randf_range(1.3, 1.8))
	_add_smoke(Vector2(825, 150), 7)
	_add_smoke(Vector2(640, 175), 5)

# ─── поле: павшие, копья, лежащие вымпелы, мелкие очаги ─────────────────────
func _layout_field() -> void:
	var kinds: Array = []
	if loser_goblin:
		kinds = [[_tex(GOB_DIR + "Spear Goblin_Idle.png"), 256, 0.48],
			[_tex(GOB_DIR + "Pig Rider_Idle.png"), 256, 0.5]]
	else:
		kinds = [[_unit_sheet(loser_color, "spearman", "Lancer_Idle.png"), 320, 0.42],
			[_unit_sheet(loser_color, "warrior", "Warrior_Idle.png"), 192, 0.55],
			[_unit_sheet(loser_color, "archer", "Archer_Idle.png"), 192, 0.55]]
	var pool: Array = []
	for kd in kinds:
		if kd[0] != null:
			pool.append(kd)
	for _i in range(34):
		if pool.is_empty():
			break
		var kd: Array = pool[_rng.randi() % pool.size()]
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var p := Vector2(_rng.randf_range(290, 930), _rng.randf_range(228, 392))
		if p.x > 640 and p.y < 330:
			p.y = _rng.randf_range(330, 392)   # не под стенами замка
		_items.append({"y": p.y, "kind": "body", "tex": kd[0], "fw": float(kd[1]),
			"k": float(kd[2]), "pos": p, "rot": side * (PI * 0.5 + _rng.randf_range(-0.14, 0.14)),
			"flip": _rng.randf() < 0.5})
	for _i in range(12):
		var p := Vector2(_rng.randf_range(290, 920), _rng.randf_range(240, 392))
		_items.append({"y": p.y, "kind": "spear", "pos": p, "rot": _rng.randf_range(-0.35, 0.35),
			"len": _rng.randf_range(52, 70)})
	# Брошенных вымпелов 3, и лежат они в РАЗНЫЕ стороны (ТЗ 25.11.2026, п. 6:
	# шесть штук с разбросом ±0.22 рад смотрели в одну сторону); свои трети
	# поля — не в кучу. Очагов на земле нет: горят замок и руины башни
	for i in range(FLAGS_DOWN.size()):
		var fx: float = 320.0 + 190.0 * float(i)
		var p := Vector2(_rng.randf_range(fx, fx + 150.0), _rng.randf_range(262, 384))
		_items.append({"y": p.y, "kind": "flag_down", "pos": p,
			"rot": float(FLAGS_DOWN[i]) + _rng.randf_range(-0.25, 0.25), "mirror": i % 2 == 1})
	# ── СТРЕЛЫ, КОПЬЯ И ШТАНДАРТ В ЗЕМЛЕ (ТЗ 25.11.2026, вечер, п. 10) ──
	# Стрелы торчат в телах (точка тела, чуть выше — рисуются поверх него) и
	# в земле между ними; два копья воткнуты остриём вниз; штандарт
	# проигравшего стоит, накренившись
	var bodies: Array = []
	for it in _items:
		if String(it["kind"]) == "body":
			bodies.append(it["pos"])
	for i in range(mini(9, bodies.size())):
		var bp: Vector2 = bodies[(i * 3) % bodies.size()]
		var ap := bp + Vector2(_rng.randf_range(-14, 14), _rng.randf_range(-4, 6))
		_items.append({"y": bp.y + 0.5, "kind": "arrow", "pos": ap,
			"tilt": _rng.randf_range(-0.55, 0.55), "len": _rng.randf_range(17, 23)})
	for _i in range(16):
		var gp := Vector2(_rng.randf_range(300, 930), _rng.randf_range(236, 392))
		if gp.x > 640 and gp.y < 330:
			gp.y = _rng.randf_range(330, 392)
		_items.append({"y": gp.y, "kind": "arrow", "pos": gp,
			"tilt": _rng.randf_range(-0.6, 0.6), "len": _rng.randf_range(20, 28)})
	for sp in [Vector2(452, 296), Vector2(604, 372)]:
		_items.append({"y": sp.y, "kind": "spear_up", "pos": sp,
			"tilt": _rng.randf_range(0.12, 0.32) * (1.0 if sp.x < 500 else -1.0), "len": _rng.randf_range(74, 84)})
	_items.append({"y": 344.0, "kind": "standard", "pos": Vector2(528, 344), "tilt": 0.38})

# ─── победители: отряд копейщиков цвета игрока со знаменем ──────────────────
func _layout_winners() -> void:
	var tex: Texture2D = _unit_sheet(winner_color, "spearman", "Lancer_Idle.png")
	if tex == null:
		return
	var rows := 4
	var cols := 5
	for r in range(rows):
		for c in range(cols):
			var p := Vector2(48.0 + float(c) * 44.0 + float(r) * 14.0, 222.0 + float(r) * 40.0)
			p += Vector2(_rng.randf_range(-4, 4), _rng.randf_range(-3, 3))
			_items.append({"y": p.y, "kind": "winner", "tex": tex, "pos": p, "k": 0.46,
				"phase": _rng.randi() % 12, "banner": r == 1 and c == 2})

# ─── отрисовка ───────────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	_t += delta
	_redraw_acc += delta
	if _redraw_acc >= 1.0 / 24.0:
		_redraw_acc = 0.0
		queue_redraw()

func _base_xf() -> Transform2D:
	var s: Vector2 = size / BASE
	return Transform2D(0.0, s, 0.0, Vector2.ZERO)

func _draw() -> void:
	var B := _base_xf()
	draw_set_transform_matrix(B)
	if _bg != null:
		draw_texture_rect(_bg, Rect2(Vector2.ZERO, BASE), false)
	for b in _bld:
		var tex: Texture2D = b["tex"]
		var src: Rect2 = b["src"]
		var k: float = b["k"]
		var sz: Vector2 = src.size * k
		draw_set_transform_matrix(B)
		_shadow(b["foot"] + Vector2(0, -4), sz.x * 0.95, 24.0, 0.35)
		draw_set_transform_matrix(B * Transform2D(float(b["rot"]), b["foot"]))
		draw_texture_rect_region(tex, Rect2(Vector2(-sz.x * 0.5, -sz.y), sz), src, b["mod"])
	draw_set_transform_matrix(B)
	for f in _fires:
		_draw_fire(f["pos"], float(f["k"]), int(f["sheet"]), float(f["phase"]))
	for s in _smokes:
		_draw_smoke(s)
	for it in _items:
		draw_set_transform_matrix(B)
		match String(it["kind"]):
			"body":
				_draw_body(B, it)
			"spear":
				_draw_spear(B, it)
			"flag_down":
				_draw_flag_down(B, it)
			"arrow":
				_draw_arrow(B, it)
			"spear_up":
				_draw_spear_up(B, it)
			"standard":
				_draw_standard(B, it)
			"winner":
				_draw_winner(B, it)
	draw_set_transform_matrix(B)
	_vignette()

func _shadow(c: Vector2, w: float, h: float, a: float) -> void:
	var pts := PackedVector2Array()
	for i in range(16):
		var ang := TAU * float(i) / 16.0
		pts.append(c + Vector2(cos(ang) * w * 0.5, sin(ang) * h * 0.5))
	draw_colored_polygon(pts, Color(0.04, 0.08, 0.03, a))

## Лист огня — ВСПЫШКА, которая вспыхивает, поднимается и догорает (так его
## и пускает GroundFX). Ровное пламя — три перекрывающиеся вспышки на точку со
## сдвигом фазы на треть жизни; каждая всплывает и чуть уходит вбок
func _draw_fire(p: Vector2, k: float, sheet: int, phase: float) -> void:
	if _fire.is_empty():
		return
	var e: Array = _fire[sheet % _fire.size()]
	var tex: Texture2D = e[0]
	var n: int = int(e[1])
	var fw: float = tex.get_size().x / float(n)
	var fh: float = tex.get_size().y
	var life_sec: float = float(n) / FIRE_FPS
	for j in range(FIRE_LAYERS):
		var tt: float = _t + phase + life_sec * float(j) / float(FIRE_LAYERS)
		var cyc: int = int(floor(tt / life_sec))
		var life: float = fmod(tt, life_sec) / life_sec
		var fr: int = mini(n - 1, int(life * float(n)))
		var jit: float = float(((cyc * 37 + j * 11 + int(phase * 13.0)) % 9) - 4) * 1.5 * k
		var sz := Vector2(fw, fh) * k
		var q: Vector2 = p + Vector2(jit, -18.0 * k * life)
		draw_texture_rect_region(tex, Rect2(q - Vector2(sz.x * 0.5, sz.y * 0.85), sz),
			Rect2(fw * fr, 0, fw, fh))

func _draw_smoke(s: Dictionary) -> void:
	if _smoke_tex == null:
		return
	var life: float = fmod(_t + float(s["phase"]), SMOKE_LIFE) / SMOKE_LIFE
	var n := 8
	var fw: float = _smoke_tex.get_size().x / float(n)
	var fh: float = _smoke_tex.get_size().y
	var fr: int = mini(n - 1, int(life * 5.0))
	var k: float = 1.4 + life * 2.8
	var p: Vector2 = s["pos"] + Vector2(float(s["drift"]) * life, -150.0 * life)
	var a: float = 0.85 * (1.0 - life) * clampf(life * 6.0, 0.0, 1.0)
	var sz := Vector2(fw, fh) * k
	draw_texture_rect_region(_smoke_tex, Rect2(p - sz * 0.5, sz), Rect2(fw * fr, 0, fw, fh),
		Color(SMOKE_TINT.r, SMOKE_TINT.g, SMOKE_TINT.b, a))

func _draw_body(B: Transform2D, it: Dictionary) -> void:
	var tex: Texture2D = it["tex"]
	var fw: float = it["fw"]
	var k: float = it["k"]
	var p: Vector2 = it["pos"]
	_shadow(p + Vector2(0, 4), fw * k * 0.45, 10.0, 0.30)
	var sz := Vector2(fw, fw) * k
	var sx := -1.0 if bool(it["flip"]) else 1.0
	draw_set_transform_matrix(B * Transform2D(float(it["rot"]), Vector2(sx, 1.0), 0.0, p))
	draw_texture_rect_region(tex, Rect2(-sz * 0.5, sz), Rect2(0, 0, fw, fw), Color(0.86, 0.80, 0.78))

func _draw_spear(B: Transform2D, it: Dictionary) -> void:
	var L: float = it["len"]
	draw_set_transform_matrix(B * Transform2D(float(it["rot"]), it["pos"]))
	draw_line(Vector2(0, 1), Vector2(L, 1), Color(0.10, 0.08, 0.05, 0.45), 3.0)
	draw_line(Vector2.ZERO, Vector2(L, 0), Color8(92, 66, 40), 3.0)
	draw_colored_polygon(PackedVector2Array([Vector2(L, -3), Vector2(L + 10, 0), Vector2(L, 3)]),
		Color8(200, 200, 205))

## Стрела, воткнутая в землю или тело: древко от точки вверх с наклоном,
## оперение на конце; у основания — короткая тень
func _draw_arrow(B: Transform2D, it: Dictionary) -> void:
	var L: float = it["len"]
	draw_set_transform_matrix(B * Transform2D(float(it["tilt"]), it["pos"]))
	draw_line(Vector2(1.5, 0), Vector2(7, 1), Color(0.05, 0.05, 0.03, 0.35), 2.0)
	draw_line(Vector2.ZERO, Vector2(0, -L), Color8(64, 46, 28), 2.6)
	draw_line(Vector2.ZERO, Vector2(0, -L), Color8(150, 116, 74), 1.4)
	for sgn in [-1.0, 1.0]:
		draw_colored_polygon(PackedVector2Array([Vector2(0, -L), Vector2(3.2 * sgn, -L + 2.0),
			Vector2(3.2 * sgn, -L + 7.5), Vector2(0, -L + 6.0)]), Color8(226, 222, 208))
	draw_line(Vector2(0, -L), Vector2(0, -L + 7.0), Color8(90, 80, 70), 1.0)

## Копьё, воткнутое остриём в землю: древко вверх с наклоном, тупой конец
## наверху, у земли — бугорок и тень
func _draw_spear_up(B: Transform2D, it: Dictionary) -> void:
	var L: float = it["len"]
	draw_set_transform_matrix(B * Transform2D(float(it["tilt"]), it["pos"]))
	_shadow(Vector2(6, 2), 26.0, 7.0, 0.30)
	draw_line(Vector2.ZERO, Vector2(0, -L), Color8(52, 36, 22), 4.6)
	draw_line(Vector2.ZERO, Vector2(0, -L), Color8(112, 80, 48), 3.0)
	draw_colored_polygon(PackedVector2Array([Vector2(-3, -3), Vector2(3, -3), Vector2(0, 5)]),
		Color8(170, 172, 178))
	draw_circle(Vector2(0, -L), 2.6, Color8(84, 60, 36))

## Штандарт проигравшего, воткнутый в землю и накренившийся: древко,
## перекладина, рваное полотнище цвета стороны с прорехой и подпалиной
func _draw_standard(B: Transform2D, it: Dictionary) -> void:
	var col: Color = Color(0.30, 0.55, 0.22) if loser_goblin else _GS.color_tint(loser_color)
	col = col.darkened(0.08)
	draw_set_transform_matrix(B * Transform2D(float(it["tilt"]), it["pos"]))
	_shadow(Vector2(16, 3), 56.0, 10.0, 0.32)
	var H := 118.0
	draw_line(Vector2(0, 4), Vector2(0, -H), Color8(46, 32, 20), 6.0)
	draw_line(Vector2(0, 4), Vector2(0, -H), Color8(108, 78, 46), 4.0)
	draw_circle(Vector2(0, -H - 3), 4.0, Color8(214, 178, 84))
	draw_line(Vector2(-3, -H + 10), Vector2(40, -H + 10), Color8(74, 52, 32), 4.0)
	var top := -H + 12.0
	var cloth := PackedVector2Array([Vector2(1, top), Vector2(38, top), Vector2(38, top + 34),
		Vector2(31, top + 46), Vector2(25, top + 37), Vector2(19, top + 50), Vector2(12, top + 39),
		Vector2(6, top + 47), Vector2(1, top + 36)])
	draw_colored_polygon(cloth, col)
	draw_polyline(cloth, col.darkened(0.45), 1.5)
	draw_line(Vector2(10, top + 2), Vector2(9, top + 36), col.darkened(0.25), 2.0)
	draw_line(Vector2(27, top + 2), Vector2(28, top + 34), col.lightened(0.18), 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2(16, top + 14), Vector2(23, top + 12),
		Vector2(24, top + 22), Vector2(17, top + 24)]), Color(0.09, 0.07, 0.05, 0.85))
	draw_circle(Vector2(32, top + 30), 5.0, Color(0.10, 0.08, 0.06, 0.55))

## Вымпел проигравшего ЛЕЖИТ на земле: древко вдоль земли, полотнище
## распластано у древка (сжато по высоте — мы смотрим сверху-сбоку), со
## складками и грязью; не стоит и не наклонено
func _draw_flag_down(B: Transform2D, it: Dictionary) -> void:
	var col: Color
	if loser_goblin:
		col = Color(0.30, 0.55, 0.22)
	else:
		col = _GS.color_tint(loser_color)
	col = col.darkened(0.05)
	var mx := -1.0 if bool(it["mirror"]) else 1.0
	draw_set_transform_matrix(B * Transform2D(float(it["rot"]), Vector2(mx, 1.0) * 1.5, 0.0, it["pos"]))
	# тень и древко
	draw_line(Vector2(-30, 2), Vector2(34, 2), Color(0.06, 0.05, 0.03, 0.4), 3.0)
	draw_line(Vector2(-30, 0), Vector2(34, 0), Color8(98, 70, 42), 3.0)
	draw_colored_polygon(PackedVector2Array([Vector2(34, -2), Vector2(41, 0), Vector2(34, 2)]),
		Color8(190, 190, 196))
	# полотнище: крепится к древку у навершия, лежит к зрителю, ласточкин хвост
	var cloth := PackedVector2Array([Vector2(6, 1), Vector2(31, 1), Vector2(33, 10),
		Vector2(27, 15), Vector2(21, 11), Vector2(14, 16), Vector2(7, 11)])
	var outline := PackedVector2Array(cloth)
	outline.append(cloth[0])
	draw_colored_polygon(cloth, col)
	draw_polyline(outline, Color(0.08, 0.05, 0.04), 1.0)
	# складки и грязь
	draw_line(Vector2(15, 2), Vector2(13, 13), col.darkened(0.35), 1.0)
	draw_line(Vector2(24, 2), Vector2(25, 12), col.darkened(0.35), 1.0)
	draw_rect(Rect2(19, 5, 6, 3), Color(0.30, 0.22, 0.14, 0.55))

func _draw_winner(B: Transform2D, it: Dictionary) -> void:
	var tex: Texture2D = it["tex"]
	var p: Vector2 = it["pos"]
	var k: float = it["k"]
	var fw := 320.0
	var sz := Vector2(fw, fw) * k
	_shadow(p + Vector2(0, sz.y * 0.5 - 50.0 * k), 70.0 * k, 12.0, 0.35)
	var fr: int = (int(_t * 8.0) + int(it["phase"])) % 12
	draw_texture_rect_region(tex, Rect2(p - sz * 0.5, sz), Rect2(fw * fr, 0, fw, fw))
	if bool(it["banner"]):
		var col := _GS.color_tint(winner_color)
		var base := p + Vector2(14, 22)
		var top := base + Vector2(0, -112)
		draw_line(base, top, Color8(110, 80, 46), 4.0)
		var wave := sin(_t * 3.0) * 3.0
		var flag := PackedVector2Array([top + Vector2(2, 2), top + Vector2(56, 16 + wave),
			top + Vector2(2, 32)])
		draw_colored_polygon(flag, col)
		var ol := PackedVector2Array(flag)
		ol.append(flag[0])
		draw_polyline(ol, Color(0.08, 0.06, 0.10), 1.5)
		for c in range(3):
			var x: float = 8.0 + float(c) * 8.0
			draw_polyline(PackedVector2Array([top + Vector2(x, 8), top + Vector2(x + 6, 17 + wave * x / 56.0),
				top + Vector2(x, 26)]), Color(0.96, 0.96, 0.94), 2.0)

func _vignette() -> void:
	var steps := 20
	for i in range(steps):
		var a := 0.55 * pow(1.0 - float(i) / float(steps), 2.0)
		var r := Rect2(Vector2(i, i) * 2.0, BASE - Vector2(i, i) * 4.0)
		draw_rect(r, Color(0.05, 0.03, 0.02, a), false, 2.0)
