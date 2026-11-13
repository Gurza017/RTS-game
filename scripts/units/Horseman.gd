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
		{"idle": "Idle", "walk": "Run", "attack": "Attack", "charge": "Run"},
		["attack"], PIXEL_SIZE)
	# Лента рывка — тот же галоп вдвое чаще (кадры общие с «walk», темп свой)
	if asp != null and asp.sprite_frames != null and asp.sprite_frames.has_animation("charge"):
		asp.sprite_frames.set_animation_speed("charge",
			asp.sprite_frames.get_animation_speed("walk") * CHARGE_ANIM_MULT)

## ── РЫВОК (ТЗ 09.11.2026, второе письмо): за charge_range (14 м) до цели —
## скачок скорости ×charge_speed_mult, галоп вдвое чаще на весь пробег,
## выброс пыли из-под копыт и звук рывка. Хук зовёт Unit на взводе разгона
const CHARGE_ANIM_MULT := 2.0
const CHARGE_PUFFS := 3
var charges_started: int = 0

func _on_charge_start(tgt: Unit) -> void:
	charges_started += 1
	var spd: float = maxf(move_speed * charge_speed_mult, 0.1)
	var ms: int = int(clampf(charge_range / spd, 0.6, 3.0) * 1000.0)
	_play_attack_anim("charge", ms)
	var mp: Vector3 = position if _local_xform else global_position
	AudioManager.play_3d("big_step", mp)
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
