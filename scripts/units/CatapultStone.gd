extends Node3D
## ═══════════════════════════════════════════════════════════════════════════
## КАМЕННОЕ ЯДРО КАТАПУЛЬТЫ (ТЗ 09.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Отдельный узел, а не запись в ядре армии (ArmyCore.ProjectileFire): стрела
## ядра находит ОДНУ жертву по касанию, а камень бьёт по ПЛОЩАДИ в точке
## падения и по постройкам. Катапульт в партии единицы, ядро в полёте одно на
## орудие раз в 7 с — узел здесь ничего не стоит (тот же выбор, что у болта
## баллисты, Ballista._spawn_bolt).
##
## Полёт: парабола от точки броска к точке падения, высота дуги — доля
## дальности; время — дальность / скорость. Удар: все чужие бойцы в круге
## splash_r получают урон от 1.0 (центр) до edge_frac (край), чужая постройка,
## задетая кругом (Building.arrow_hits) или назначенная целью, — урон ×
## bld_mult. Пыль GroundFX и звук удара баллисты. Своих ядро не задевает —
## дружественного огня в игре нет ни у кого.
##
## Часы — физическая дельта (игровое время), а не стена кадра

const _OptStone := preload("res://scripts/perf_config.gd")
const _GSStone := preload("res://scripts/game_settings.gd")

## Лента вращения: 4 кадра по 128 px
const FRAMES := 4
const FRAME_PX := 128
const SPIN_FPS := 12.0
const PIXEL := 0.016
## Пыль удара (лист GroundFX.SHEET_DUST1, как у баллисты)
const DUST_SHEET := 7   # GroundFX.SHEET_TRACE — белый след снаряда (ТЗ 13.11.2026)
const DUST_PUFFS := 4
const DUST_SIZE := 2.4
const DUST_LIFE := 0.7

var from: Vector3 = Vector3.ZERO
var to: Vector3 = Vector3.ZERO
var arc_h: float = 4.0
var dur: float = 1.0
var dmg: float = 0.0
var splash_r: float = 3.0
var edge_frac: float = 0.35
var bld_mult: float = 4.0
var fac: int = 0
var shooter = null                  # сырая ссылка (правило 5)
var target_bld = null               # назначенная постройка (сырая ссылка)
var delay: float = 0.0              # пауза до вылета: кадр броска ленты орудия

var _k: float = 0.0
var _t: float = 0.0
var _spr: Sprite3D = null
var _landed: bool = false
var _shot_played: bool = false

## ── ПО ТЕГАМ Stone Projectile.aseprite (catapult_stone_v2) ────────────────
## Все кадры исходника — 100 мс: «Stone Spinning» (4 кадра) — 10 к/с, «Stone
## Explosion» (6 кадров) — 0.6 с, каждый кадр, включая последний, по 0.1 с
const V2_SPIN_FPS := 10.0
const V2_IMPACT_FPS := 10.0
## Стендам: выстрелов озвучено, ядер снято (катапульта пала до вылета)
static var shots_voiced: int = 0
static var cancelled_total: int = 0

## Видно ли игроку точку (туман войны): своё ядро — всегда
func _fog_shows(p: Vector3) -> bool:
	if fac == Constants.FACTION_PLAYER:
		return true
	var fog = GameManager.fog
	if fog == null or not is_instance_valid(fog) or not bool(fog.get("enabled")):
		return true
	return bool(fog.call("is_lit", p.x, p.z))

func _voice_shot() -> void:
	if _shot_played:
		return
	_shot_played = true
	shots_voiced += 1
	AudioManager.play_3d("catapult_whoosh" if _OptStone.catapult_stone_v2 else "catapult_shot", from)

## Стендам: последняя точка удара и число задетых
static var last_impact: Vector3 = Vector3.INF
static var last_victims: int = 0
static var last_bld_hits: int = 0
static var landed_total: int = 0
static var last_splash_r: float = 0.0
static var last_bld_mult: float = 0.0

static var _tex: Texture2D = null

static func _texture() -> Texture2D:
	if _tex == null and ResourceLoader.exists(_GSStone.CATAPULT_STONE_SHEET):
		_tex = load(_GSStone.CATAPULT_STONE_SHEET) as Texture2D
	return _tex

func launch(p_from: Vector3, p_to: Vector3, speed: float, arc_frac: float) -> void:
	from = p_from
	to = p_to
	var d: float = Vector2(to.x - from.x, to.z - from.z).length()
	arc_h = maxf(d * arc_frac, 2.0)
	dur = maxf(d / maxf(speed, 0.1), 0.4)
	position = from

func _ready() -> void:
	add_to_group("catapult_stones")
	var tex := _texture()
	if tex != null:
		_spr = Sprite3D.new()
		_spr.texture = tex
		_spr.region_enabled = true
		_spr.region_rect = Rect2(0, 0, FRAME_PX, FRAME_PX)
		_spr.pixel_size = PIXEL
		_spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		_spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		_spr.shaded = false
		_spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_spr)
	else:
		# Ленты нет (экспорт без ассета) — серый шар, чтобы ядро было видно
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.25
		sm.height = 0.5
		mi.mesh = sm
		add_child(mi)
	visible = delay <= 0.0
	set_physics_process(true)

func _physics_process(delta: float) -> void:
	if _landed:
		return
	var v2: bool = _OptStone.catapult_stone_v2
	if delay > 0.0:
		# Катапульта разбита до кадра броска — камню вылетать неоткуда
		if v2 and (shooter == null or not is_instance_valid(shooter) or (shooter as Node).is_queued_for_deletion()
				or (shooter.has_method("is_dead") and bool(shooter.call("is_dead")))):
			_landed = true
			cancelled_total += 1
			queue_free()
			return
		delay -= delta
		if delay > 0.0:
			return
		visible = true
		# Звук броска — в миг вылета, а не в миг приказа
		if v2:
			_voice_shot()
		else:
			AudioManager.play_3d("catapult_shot", from)
	elif v2 and not _shot_played:
		# Без паузы броска звук прежде не звучал вовсе (он жил в ветке delay)
		_voice_shot()
	_t += delta
	_k = minf(_k + delta / dur, 1.0)
	position = from.lerp(to, _k) + Vector3(0.0, arc_h * 4.0 * _k * (1.0 - _k), 0.0)
	if _spr != null:
		var f: int = int(_t * (V2_SPIN_FPS if v2 else SPIN_FPS)) % FRAMES
		_spr.region_rect = Rect2(f * FRAME_PX, 0, FRAME_PX, FRAME_PX)
	if v2:
		visible = _fog_shows(position)
	if _k >= 1.0:
		_land()

## Задел ли круг удара постройку: точка падения, сдвинутая к центру здания на
## радиус удара, попадает в его круг (Building.arrow_hits). Без сдвига ядро,
## легшее у стены с разбросом, проходило мимо коробки и не снимало ничего
func _touches(b: Building, impact: Vector3) -> bool:
	if b.arrow_hits(impact):
		return true
	var bp: Vector3 = b.global_position
	var to := Vector3(bp.x - impact.x, 0.0, bp.z - impact.z)
	var dl: float = to.length()
	if dl < 0.01:
		return true
	return b.arrow_hits(impact + to * (minf(splash_r, dl) / dl))

func _land() -> void:
	_landed = true
	var atk: Node3D = null
	if shooter != null and is_instance_valid(shooter) and not (shooter as Node).is_queued_for_deletion():
		atk = shooter as Node3D
	var impact: Vector3 = to
	var victims: int = 0
	# ── ПО БОЙЦАМ: круг splash_r, урон спадает к краю ───────────────────────
	if GameManager.unit_grid != null:
		for n in GameManager.unit_grid.query_radius(impact, splash_r):
			if n == null or not is_instance_valid(n):
				continue
			var u := n as Unit
			if u == null or u.is_dead() or int(u.faction) == fac \
					or int(u.faction) == Constants.FACTION_NEUTRAL or u.garrisoned:
				continue
			var up: Vector3 = u.global_position
			var dd: float = Vector2(up.x - impact.x, up.z - impact.z).length()
			if dd > splash_r:
				continue
			var k: float = lerpf(1.0, edge_frac, clampf(dd / maxf(splash_r, 0.01), 0.0, 1.0))
			u.take_damage(dmg * k, atk)
			victims += 1
	# ── ПО ПОСТРОЙКАМ: назначенная цель или любая чужая, задетая ударом ─────
	var bld_hits: int = 0
	var hit_b: Building = null
	var tb = target_bld
	if tb != null and is_instance_valid(tb) and tb is Building and not (tb as Building).is_dead() \
			and _touches(tb as Building, impact):
		hit_b = tb as Building
		(tb as Building).take_damage(dmg * bld_mult, atk)
		bld_hits += 1
	elif is_inside_tree():
		for g in Constants.enemy_building_groups(fac):
			for nb in get_tree().get_nodes_in_group(String(g)):
				if not is_instance_valid(nb):
					continue
				var b := nb as Building
				if b == null or b.is_dead() or int(b.faction) == fac \
						or int(b.faction) == Constants.FACTION_NEUTRAL:
					continue
				if _touches(b, impact):
					hit_b = b
					b.take_damage(dmg * bld_mult, atk)
					bld_hits += 1
					break
			if bld_hits > 0:
				break
	last_impact = impact
	last_victims = victims
	last_bld_hits = bld_hits
	landed_total += 1
	last_splash_r = splash_r
	last_bld_mult = bld_mult
	AudioManager.play_3d("catapult_hit", impact)
	AudioManager.play_3d("big_step", impact)
	var fx = GameManager.ground_fx()
	if fx != null and fx.has_method("puff"):
		for i in range(DUST_PUFFS):
			var a: float = TAU * float(i) / float(DUST_PUFFS)
			var off := Vector3(cos(a), 0.0, sin(a)) * (0.0 if i == 0 else splash_r * 0.35)
			var p: Vector3 = impact + off
			p.y = GameManager.get_terrain_height(p.x, p.z)
			fx.puff(DUST_SHEET, p, DUST_SIZE * (1.0 if i == 0 else 0.7), DUST_LIFE,
				Vector3(off.x * 0.3, 0.6, off.z * 0.3), 0.9)
	var par: Node = get_parent()
	if par != null:
		_spawn_impact_fx(par, impact, hit_b)
	if par != null:
		par.remove_child(self)
	queue_free()

## ── УДАР: РАСКОЛ И КАМЕНЬ В ЗЕМЛЕ (ТЗ 11.11.2026, четвёртое письмо) ─────────
## Лист Stone Projectile (6 кадров: камень → раскол → осколки) лежал в ассетах
## неподключённым. В точке падения он проигрывается один раз, а сам камень
## (Stone_Idle) остаётся торчать из земли верхней половиной — как стрела.
## Лежит STUCK_SEC, тает STUCK_FADE_SEC; на карте не больше STUCK_MAX камней
## (старейший уходит). Узлы — два Sprite3D с твином, тика нет
const IMPACT_FRAMES := 6
const IMPACT_FRAME_PX := 256
const IMPACT_SEC := 0.48
const IMPACT_PIXEL := 0.016
const STUCK_SEC := 45.0
const STUCK_FADE_SEC := 3.0
const STUCK_MAX := 48
## Какая доля высоты камня видна над землёй
const STUCK_SHOW_FRAC := 0.5
static var _idle_cut: float = -1.0
static var _impact_tex: Texture2D = null
static var _idle_tex: Texture2D = null

## Листы ядра — под экраном загрузки, а не в миг первого выстрела (art_prewarm)
static func prewarm() -> void:
	_texture()
	if _impact_tex == null and ResourceLoader.exists(_GSStone.CATAPULT_IMPACT_SHEET):
		_impact_tex = load(_GSStone.CATAPULT_IMPACT_SHEET) as Texture2D
	if _idle_tex == null and ResourceLoader.exists(_GSStone.CATAPULT_STONE_IDLE):
		_idle_tex = load(_GSStone.CATAPULT_STONE_IDLE) as Texture2D
static var _stuck: Array = []
## Стендам: длительность последнего взрыва, с
static var impact_sec_last: float = 0.0
## Подъём центра кадра взрыва: низ рисунка (по всем кадрам) — на грунте, а не
## на 0.68 м под ним (прежние 0.55 м прятали низ облака в землю)
static var _lift: float = -1.0
static func _impact_lift() -> float:
	if _lift < 0.0:
		_lift = 0.55
		if _impact_tex != null:
			var img: Image = _impact_tex.get_image()
			if img != null:
				var fw: int = img.get_width() / IMPACT_FRAMES
				var bot: int = 0
				for f in range(IMPACT_FRAMES):
					var r: Rect2i = img.get_region(Rect2i(f * fw, 0, fw, img.get_height())).get_used_rect()
					if r.size.y > 0:
						bot = maxi(bot, r.end.y)
				if bot > 0:
					_lift = (float(bot) - float(img.get_height()) * 0.5) * IMPACT_PIXEL
	return _lift
## Стендам: показано расколов и оставлено камней
static var impacts_shown: int = 0
static var stuck_total: int = 0

## ── КАМЕНЬ, ПОПАВШИЙ В ПОСТРОЙКУ, В НЕЙ НЕ ОСТАЁТСЯ (ТЗ 19.12.2026, ручка
## stone_hit_clean) ── Ядро, легшее в основание башни, оставляло «камень в
## земле» прямо под её рисунком: десяток залпов — и куча камней висит поверх
## вышки с чужой глубиной. Теперь попадание в постройку даёт только раскол;
## часть камней (REBOUND_CHANCE) отлетает и ложится ВОКРУГ основания — за
## кромкой рисунка, не в воде и не в другом доме; легшие ЗА постройкой
## (дальше от зрителя) мельче — до REBOUND_FAR_SCALE
const REBOUND_CHANCE := 0.45
const REBOUND_MIN := 0.5
const REBOUND_MAX := 2.0
const REBOUND_FAR_SCALE := 0.7
const REBOUND_FAR_M := 3.0
static var _fx_rng: RandomNumberGenerator = null
## Стендам: камней погашено попаданием, отлетело к основанию, последний масштаб
static var hits_cleaned: int = 0
static var rebounds_total: int = 0
static var last_stuck_scale: float = 1.0
static var last_stuck_pos: Vector3 = Vector3.INF

## Куда ложится камень после удара: [точка, масштаб]; точка INF — камня нет
func _stuck_place(impact: Vector3, hit_b: Building) -> Array:
	if not _OptStone.stone_hit_clean:
		return [impact, 1.0]
	var inside: bool = GameManager.in_building(impact.x, impact.z)
	if hit_b != null and is_instance_valid(hit_b):
		var c: Vector3 = hit_b.ring_center()
		var rr: float = hit_b.ring_radius()
		var dc: float = Vector2(impact.x - c.x, impact.z - c.z).length()
		if dc < rr + REBOUND_MIN or hit_b.arrow_hits(impact):
			inside = true
	if not inside:
		return [impact, _depth_scale(impact, hit_b)]
	hits_cleaned += 1
	if hit_b == null or not is_instance_valid(hit_b):
		return [Vector3.INF, 1.0]
	if _fx_rng == null:
		_fx_rng = RandomNumberGenerator.new()
		_fx_rng.seed = 190126
	if _fx_rng.randf() > REBOUND_CHANCE:
		return [Vector3.INF, 1.0]
	var c2: Vector3 = hit_b.ring_center()
	for _try in range(4):
		var a: float = _fx_rng.randf() * TAU
		var r: float = hit_b.ring_radius() + _fx_rng.randf_range(REBOUND_MIN, REBOUND_MAX)
		var p := Vector3(c2.x + cos(a) * r, 0.0, c2.z + sin(a) * r)
		if GameManager.is_water(p.x, p.z) or GameManager.in_building(p.x, p.z):
			continue
		rebounds_total += 1
		return [p, _depth_scale(p, hit_b)]
	return [Vector3.INF, 1.0]

## Камень за постройкой (дальше от зрителя) мельче: «перспектива» кучи
func _depth_scale(p: Vector3, hit_b: Building) -> float:
	if hit_b == null or not is_instance_valid(hit_b) or not GameManager.camera_axes_valid():
		return 1.0
	var f: Vector3 = GameManager.camera_forward()
	f.y = 0.0
	if f.length_squared() < 1e-6:
		return 1.0
	var c: Vector3 = hit_b.ring_center()
	var d: float = (p - c).dot(f.normalized())
	return lerpf(1.0, REBOUND_FAR_SCALE, clampf(d / REBOUND_FAR_M, 0.0, 1.0))

func _spawn_impact_fx(par: Node, impact: Vector3, hit_b: Building = null) -> void:
	if _impact_tex == null and ResourceLoader.exists(_GSStone.CATAPULT_IMPACT_SHEET):
		_impact_tex = load(_GSStone.CATAPULT_IMPACT_SHEET) as Texture2D
	if _idle_tex == null and ResourceLoader.exists(_GSStone.CATAPULT_STONE_IDLE):
		_idle_tex = load(_GSStone.CATAPULT_STONE_IDLE) as Texture2D
	var gy: float = GameManager.get_terrain_height(impact.x, impact.z)
	if GameManager.is_water(impact.x, impact.z):
		return          # в воду — всплеск даёт пыль/брызги, камня на дне не видно
	if _impact_tex != null:
		var fx := Sprite3D.new()
		fx.texture = _impact_tex
		fx.hframes = IMPACT_FRAMES
		fx.frame = 0
		var v2: bool = _OptStone.catapult_stone_v2
		fx.pixel_size = IMPACT_PIXEL
		fx.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		fx.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		fx.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		fx.shaded = false
		fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_to_group("catapult_debris")
		par.add_child(fx)
		fx.global_position = Vector3(impact.x, gy + (_impact_lift() if v2 else 0.55), impact.z)
		var tw := fx.create_tween()
		if v2:
			# Каждый кадр, включая последний, держится 1/V2_IMPACT_FPS; узел
			# уходит ровно после последнего кадра (прежде tween_property доходил
			# до кадра 5 в самый миг освобождения — последний кадр не показывался)
			var tot: float = float(IMPACT_FRAMES) / V2_IMPACT_FPS
			tw.tween_method(func(v: float):
				if is_instance_valid(fx):
					fx.frame = mini(int(v), IMPACT_FRAMES - 1), 0.0, float(IMPACT_FRAMES) - 0.001, tot)
			fx.visible = _fog_shows(impact)
			impact_sec_last = tot
		else:
			tw.tween_property(fx, "frame", IMPACT_FRAMES - 1, IMPACT_SEC)
		tw.tween_callback(fx.queue_free)
		impacts_shown += 1
	var place: Array = _stuck_place(impact, hit_b)
	var sp: Vector3 = place[0]
	if _idle_tex != null and sp.is_finite():
		var st := Sprite3D.new()
		st.texture = _idle_tex
		var h: float = float(_idle_tex.get_height())
		var w: float = float(_idle_tex.get_width())
		# Видна верхняя половина камня (по занятой области кадра): нижняя — «в земле»
		if _idle_cut < 0.0:
			var used: Rect2i = _idle_tex.get_image().get_used_rect()
			_idle_cut = float(used.position.y) + float(used.size.y) * STUCK_SHOW_FRAC if used.size.y > 0 else h * 0.5
		var cut: float = _idle_cut
		st.region_enabled = true
		st.region_rect = Rect2(0.0, 0.0, w, cut)
		st.centered = false
		st.offset = Vector2(-w * 0.5, 0.0)
		st.pixel_size = PIXEL
		st.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		st.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		st.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		st.shaded = false
		st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		st.add_to_group("catapult_debris")
		par.add_child(st)
		st.global_position = Vector3(sp.x, GameManager.get_terrain_height(sp.x, sp.z), sp.z)
		st.scale = Vector3.ONE * float(place[1])
		last_stuck_scale = float(place[1])
		last_stuck_pos = sp
		st.visible = false
		var tw2 := st.create_tween()
		# Появляется, когда раскол отыграл первые кадры
		tw2.tween_interval((float(IMPACT_FRAMES) / V2_IMPACT_FPS if _OptStone.catapult_stone_v2 else IMPACT_SEC) * 0.5)
		if _OptStone.catapult_stone_v2 and not _fog_shows(impact):
			pass        # в тумане камень не показывается вовсе
		else:
			tw2.tween_callback(st.show)
		tw2.tween_interval(STUCK_SEC)
		tw2.tween_property(st, "modulate:a", 0.0, STUCK_FADE_SEC)
		tw2.tween_callback(st.queue_free)
		stuck_total += 1
		# Потолок: старейший камень уходит сразу (сырые ссылки — правило 5)
		var keep: Array = []
		for o in _stuck:
			if o != null and is_instance_valid(o) and not (o as Node).is_queued_for_deletion():
				keep.append(o)
		keep.append(st)
		while keep.size() > STUCK_MAX:
			var old = keep.pop_front()
			if old != null and is_instance_valid(old):
				(old as Node).queue_free()
		_stuck = keep
