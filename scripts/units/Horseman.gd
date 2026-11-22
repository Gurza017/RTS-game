extends Unit
## ═══════════════════════════════════════════════════════════════════════════
## ВСАДНИК — ТЯЖЁЛАЯ КОННИЦА ЛЮДЕЙ (ТЗ 09.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## По механике — наездник на кабане: разгон, таран с затаптыванием первого
## ряда и отлётом второго, напор на каждом ударе. Всё это базовое (Unit:
## charge_range > 0 включает ветку натиска, charge_push_mult > 1 — отброс),
## числа — в unit_stats_config.STATS.horseman: запас, броня и напор выше
## кабаньих, скорость чуть ниже. Охоты-сканера свиноконницы (GoblinPigRider.
## _tick_hunt) у всадника нет: это отряд игрока, цели ему даёт приказ и общее
## авто-агро, а вес целей конницы (target_prio_mode 2) — тот же, что у кабана:
## стрелок и мечник тянут, копейщик в «Защите» отталкивает

const _Art := preload("res://scripts/units/NewUnitArt.gd")

## Размер пикселя: кадр 320 px, всадник в нём 157 px — ~2.0 м со всадником;
## на ~15 % крупнее людского масштаба 0.0108: тяжёлая конница (снимок 09.11)
const PIXEL_SIZE := 0.0125
## Габарит коня: радиус расталкивания и кольца крупнее пехотных
const BODY_SCALE := 1.45

var _combo: int = 0
var _attack_2: float = 0.0

func _ready() -> void:
	_apply_config_stats("horseman")
	_attack_2 = _UStats.stat("horseman", "attack_2", attack_damage * 1.4)
	display_name = "Всадник"
	super._ready()
	var asp: AnimatedSprite3D = _Art.attach(self, "horseman",
		_Art.SETS["horseman"][0], _Art.SETS["horseman"][1], PIXEL_SIZE)
	# Лента рывка — тот же галоп вдвое чаще (кадры общие с «walk», темп свой)
	if asp != null and asp.sprite_frames != null and asp.sprite_frames.has_animation("charge"):
		asp.sprite_frames.set_animation_speed("charge",
			asp.sprite_frames.get_animation_speed("walk") * CHARGE_ANIM_MULT)
	if asp != null:
		_add_lance_anim(asp.sprite_frames)

## ── КОПЬЁ НАПЕРЕВЕС НА РАЗГОНЕ (ТЗ 18.11.2026, третье письмо) ──────────────
## Своей ленты «скачет с опущенным копьём» в паке нет: лента Attack — замах
## (кадры 1-3), выпад (4) и копьё вперёд (5-7). Лента «lance» — эти три кадра
## по кругу; включается с первого кадра разгона и держится до удара и прорыва.
## Общей отрисовке лента — это целый лист (Unit._sheet_table), поэтому кадры
## вырезаются в свой лист один раз на набор SpriteFrames
const LANCE_FROM := 5
const LANCE_FRAMES := 3
const LANCE_FPS := 9.0
static var lance_built: int = 0

static func _add_lance_anim(sf: SpriteFrames) -> void:
	if sf == null or sf.has_animation("lance") or not sf.has_animation("attack"):
		return
	if sf.get_frame_count("attack") < LANCE_FROM + LANCE_FRAMES:
		return
	var first := sf.get_frame_texture("attack", 0) as AtlasTexture
	if first == null or first.atlas == null:
		return
	var img: Image = first.atlas.get_image()
	if img == null:
		return
	if img.is_compressed():
		img.decompress()
	var fw: int = int(first.region.size.x)
	var fh: int = int(first.region.size.y)
	var y0: int = int(first.region.position.y)
	if fw <= 0 or fh <= 0 or (LANCE_FROM + LANCE_FRAMES) * fw > img.get_width():
		return
	var sub: Image = Image.create(fw * LANCE_FRAMES, fh, false, img.get_format())
	for i in range(LANCE_FRAMES):
		sub.blit_rect(img, Rect2i((LANCE_FROM + i) * fw, y0, fw, fh), Vector2i(i * fw, 0))
	var tex := ImageTexture.create_from_image(sub)
	sf.add_animation("lance")
	sf.set_animation_loop("lance", true)
	sf.set_animation_speed("lance", LANCE_FPS)
	for i2 in range(LANCE_FRAMES):
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2(float(i2 * fw), 0.0, float(fw), float(fh))
		sf.add_frame("lance", at)
	lance_built += 1

## ── РЫВОК (ТЗ 09.11.2026, второе письмо): за charge_range (14 м) до цели —
## скачок скорости ×charge_speed_mult, галоп вдвое чаще на весь пробег,
## выброс пыли из-под копыт и звук рывка. Хук зовёт Unit на взводе разгона
const CHARGE_ANIM_MULT := 2.0
const CHARGE_PUFFS := 3
var charges_started: int = 0
static var lance_starts: int = 0
## Сколько копьё держится вперёд сверх расчётного времени до контакта, мс
const LANCE_HOLD_MS := 900

func _on_charge_start(tgt: Unit) -> void:
	charges_started += 1
	GameManager.squad_marker_event(squad_id, faction, 6)
	var spd: float = maxf(move_speed * charge_speed_mult, 0.1)
	var ms: int = int(clampf(charge_range / spd, 0.6, 3.0) * 1000.0)
	# Копьё наперевес — с первого кадра разгона и до удара с прорывом; набор
	# скорости плавный, поэтому срок с запасом (ленты нет — прежний галоп)
	if _has_anim("lance"):
		lance_starts += 1
		_play_attack_anim("lance", ms + int(_Opt.charge_accel_sec * 1000.0) + LANCE_HOLD_MS)
	else:
		_play_attack_anim("charge", ms)
	var mp: Vector3 = position if _local_xform else global_position
	AudioManager.play_3d("big_step", mp)
	# ТЗ 18.11.2026 (второе письмо): облака пыли в кадр старта нет — пыль из-под
	# копыт нарастает вместе со скоростью (Unit.dust_gain → GroundFX)
	if _Opt.charge_accel_sec > 0.0:
		return
	var fx = GameManager.ground_fx()
	if fx == null or not fx.has_method("puff"):
		return
	var back := Vector3.ZERO
	if tgt != null and is_instance_valid(tgt):
		var tp: Vector3 = tgt.global_position
		back = Vector3(mp.x - tp.x, 0.0, mp.z - tp.z)
	if back.length_squared() > 1e-4:
		back = back.normalized()
	for i in range(CHARGE_PUFFS):
		var p: Vector3 = mp + back * (0.4 + 0.5 * float(i))
		p.y = GameManager.get_terrain_height(p.x, p.z)
		fx.puff(0, p, 1.8 - 0.3 * float(i), 0.8, back * 1.2 + Vector3(0.0, 0.5, 0.0), 0.85)

## Натиск по копытам — лязг доспеха поверх удара (звук без вызова в банке)
func _charge_impact(tu: Unit, dirn: Vector3) -> void:
	super._charge_impact(tu, dirn)
	AudioManager.play_3d("metal_punch", position if _local_xform else global_position)

## Каждый третий удар — мощный (тот же ритм, что у кабана: 2 + 1)
func _strike_damage() -> float:
	_combo += 1
	_play_attack_anim("attack", 700)
	if _combo >= 3:
		_combo = 0
		return _attack_2
	return attack_damage

## Вес целей конницы при выборе (BestEnemyPrio): см. GoblinPigRider
func target_prio_mode() -> int:
	if red_prio_mode():
		return 3
	return 2

## Конница — желанная цель копейщика, но не стрелка: обычный вес
func cav_target_weight() -> float:
	return 1.0

func sep_radius() -> float:
	return SEP_MIN_DIST * BODY_SCALE

func ring_scale() -> float:
	return BODY_SCALE

func pick_body_h() -> float:
	return 1.3

func pick_radius() -> float:
	return 0.7

func aim_height() -> float:
	return 1.1

func _sfx_swing() -> String:
	return "sword_attack"

func _sfx_hit() -> String:
	return "sword_hit"
