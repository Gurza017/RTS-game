extends Unit
const _OptSw := preload("res://scripts/perf_config.gd")
## ═══════════════════════════════════════════════════════════════════════════
## ДВУРУЧНИК — УДАРНАЯ ПЕХОТА (ТЗ 09.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Ориентир владельца: «по роли ближе к тушам, но немного слабее и
## мобильнее». От туши взят ВЗМАХ (BigGoblin._sweep_now): удар задевает
## главную цель и до sweep_max − 1 врагов в секторе перед бойцом, соседям —
## доля sweep_frac урона и отброс sweep_knockback по тому же каналу, что у
## туши и конницы (apply_knockback). Своей механики отбрасывания не заводится.
##
## Касание по кадру замаха — базовое (_hit_delay_ms → _release_hit →
## _after_melee_hit): взмах соседям идёт ТЕМ ЖЕ событием, что и удар по
## главной цели, промах по ней (ушла за досягаемость) — промах и по соседям.
## Числа — unit_stats_config.STATS.swordsman, читаются один раз при рождении
## (правило 4: ни словаря, ни строки в ударе)

const _Art := preload("res://scripts/units/NewUnitArt.gd")

## Кадр 320 px, фигура 121 px — чуть выше мечника, ниже копейщика с древком
const PIXEL_SIZE := 0.0108
## Лента удара — 12 кадров по 100 мс; клинок доходит до цели к 5-му
const HIT_FRAME_MS := 450
const ATTACK_ANIM_MS := 1100
## Каждый HEAVY_EVERY-й взмах — мощный (attack_2)
const HEAVY_EVERY := 3

var _swing: int = 0
var _attack_2: float = 0.0
var _sweep_max: int = 3
var _sweep_frac: float = 0.6
var _sweep_cos: float = 0.25
var _sweep_knock: float = 0.7

## Стендам
var sweeps: int = 0
var swept_total: int = 0
## Стендам: больше всего соседей, задетых одним взмахом
var sweep_best: int = 0

func _ready() -> void:
	_apply_config_stats("swordsman")
	_attack_2 = _UStats.stat("swordsman", "attack_2", attack_damage * 1.35)
	_sweep_max = int(_UStats.stat("swordsman", "sweep_max", 3.0))
	_sweep_frac = _UStats.stat("swordsman", "sweep_frac", 0.6)
	_sweep_cos = _UStats.stat("swordsman", "sweep_arc_cos", 0.25)
	_sweep_knock = _UStats.stat("swordsman", "sweep_knockback", 0.7)
	_read_rage_cfg()
	display_name = "Двуручник"
	super._ready()
	_Art.attach(self, "swordsman", _Art.SETS["swordsman"][0], _Art.SETS["swordsman"][1], PIXEL_SIZE)

func _strike_damage() -> float:
	# ── СЕРИЯ «ЯРОСТНОЙ АТАКИ» (см. раздел ниже) ───────────────────────────
	# Чередование «обычный → мощный → …» на любую длину серии; лента взмаха
	# укорочена в ту же долю, что и перезарядка, иначе второй взмах начинался
	# бы раньше, чем кончится лента первого
	if rage_active():
		var strong: bool = (_rage_step % 2) == 1
		_rage_step += 1
		_rage_left -= 1
		rage_hits_done += 1
		# Серия выбита: конец рывка разбирает визуальный тик, а у тихой строки
		# (ленту удара ставит ядро, row_look_play) его нет до срока
		# _vis_extra_wake_ms — будим картинку явно
		if _rage_left <= 0:
			mark_pose_dirty(19)
		_play_attack_anim("attack", int(float(ATTACK_ANIM_MS) * maxf(_rage_cd, RAGE_CD_FLOOR)))
		if strong:
			rage_strong_done += 1
			return _attack_2
		return attack_damage
	_swing += 1
	_play_attack_anim("attack", ATTACK_ANIM_MS)
	if _swing % HEAVY_EVERY == 0:
		return _attack_2
	return attack_damage

# ═════════════════════════════════════════════════════════════════════════════
# ЯРОСТНАЯ АТАКА ДВУРУЧНИКА (ТЗ 09.11.2026, третье письмо, п. 3)
# ═════════════════════════════════════════════════════════════════════════════
# По образцу Warrior (узел swordsman_1d, раздача — GameManager.squad_start_rage:
# [R], двойной ПКМ, кнопка панели, самозапуск на первом ударе). Признак ПОВЕРХ
# состояния, а не новое State: приказ у бойца обычный, меняются скорость,
# перезарядка, ротация ударов и напор. Щита у двуручника нет — ни стены щитов,
# ни замедления под щитом здесь нет. Взмах по соседям (_after_melee_hit) в
# серии идёт как обычно: серия даёт ЧАЩЕ, а не ШИРЕ.
# Потолок по времени обязателен (как у мечника): до врага можно не добежать.
# Числа — STATS.swordsman (rage_*), умолчания здесь
const RAGE_CD_FLOOR := 0.26
## Конец рывка — ближайший чужой в RUSH_AGGRO_R берётся целью тем же тиком;
## никого нет — окно «горячки» RUSH_HOT_SEC, где авто-агро видит RUSH_AGGRO_R
const RUSH_AGGRO_R := 18.2   # 14 × 1.3 (ТЗ 13.11.2026, вечер)
const RUSH_HOT_SEC := 6.0

var _rage_hits: int = 8
var _rage_speed: float = 1.35
var _rage_cd: float = 0.5
var _rage_sec: float = 16.0
var _rage_push: float = 2.0

var _rage_left: int = 0
var _rage_until_ms: int = 0
var _rage_step: int = 0
var _rush_pending: bool = false
var _rush_hot_until_ms: int = 0
## Стендам
var rage_hits_done: int = 0
var rage_strong_done: int = 0
var rush_aggro_count: int = 0
var rush_hot_count: int = 0
## Прибавка ударов от кузницы (bonus_rage_hits — ключ общий с мечником)
var _forge_ver: int = -1
var _rage_bonus_hits: int = 0

func _read_rage_cfg() -> void:
	_rage_hits = int(_UStats.stat("swordsman", "rage_hits", 8.0))
	_rage_speed = _UStats.stat("swordsman", "rage_speed_mult", 1.35)
	_rage_cd = _UStats.stat("swordsman", "rage_cd_mult", 0.5)
	_rage_sec = _UStats.stat("swordsman", "rage_sec", 16.0)
	_rage_push = _UStats.stat("swordsman", "rage_push_mult", 2.0)

func rage_hits_total() -> int:
	if _forge_ver != GameManager.bonus_version:
		_forge_ver = GameManager.bonus_version
		_rage_bonus_hits = int(round(GameManager.unit_bonus(faction, "swordsman", "bonus_rage_hits")))
	return _rage_hits + _rage_bonus_hits

## Включить приём. Зовёт GameManager.squad_start_rage, один раз на бойца
func start_rage_dash() -> void:
	GameManager.tm_ability("rage_dash", faction)
	if state == State.DEAD:
		return
	_rage_light = false
	GameManager.squad_marker_event(squad_id, faction, 5)
	_rage_left = rage_hits_total()
	_rage_step = 0
	_rage_until_ms = Unit.game_ms() + int(_rage_sec * 1000.0)
	_rush_pending = true
	mark_pose_dirty(19)
	_wake_process()
	# Рык ярости (письмо 12.11.2026) — один на отряд в окно KNIGHT_ANGRY_GAP
	if _OptSw.knight_roar:
		AudioManager.squad_voice("knight_roar", _voice_key(), global_position,
			AudioManager.roar_chance(1.0), AudioManager.KNIGHT_ANGRY_GAP)   # реже — письмо 15.11.2026

## ── СРЫВ ИЗ «ЗАЩИТЫ» В РЫВОК (ТЗ 18.11.2026, письмо 12) ───────────────────
## Тот же отрядный срыв, что у мечников (GameManager._sweep_wall_charge): full —
## «Ярость» куплена и готова; иначе облегчённая серия (числа мечника)
const WALL_LIGHT_HITS := 4
const WALL_LIGHT_SPEED_MULT := 1.25
const WALL_LIGHT_CD_MULT := 0.75
const WALL_LIGHT_PUSH_MULT := 1.4
const WALL_LIGHT_SEC := 9.0
var _rage_light: bool = false
var _wall_push_until_ms: int = 0
var wall_charges: int = 0

func rage_light() -> bool:
	return _rage_light and rage_active()

func _series_full_pace() -> bool:
	return rage_active()

func start_wall_charge(full: bool) -> void:
	GameManager.squad_marker_event(squad_id, faction, 5)
	if state == State.DEAD:
		return
	wall_charges += 1
	GameManager.squad_rush_push(squad_id)
	_wall_push_until_ms = Unit.game_ms() + int(_OptSw.wall_push_sec * 1000.0)
	if full:
		if not rage_active():
			start_rage_dash()
		_rage_light = false
	else:
		_rage_light = true
		_rage_left = WALL_LIGHT_HITS
		_rage_step = 0
		_rage_until_ms = Unit.game_ms() + int(WALL_LIGHT_SEC * 1000.0)
		_rush_pending = true
	# Шаг подхода мог вести автопилот ядра со скоростью, снятой ДО срыва
	# (отряд шёл к врагу шагом всю серию): аренда снимается, шаг — заново
	_core_release()
	wake_physics()
	mark_pose_dirty(19)
	_wake_process()

func drop_abilities() -> void:
	super.drop_abilities()
	_rage_light = false
	_rage_left = 0
	_rage_until_ms = 0
	_rush_pending = false

func rage_active() -> bool:
	return _rage_left > 0 and Unit.game_ms() < _rage_until_ms

func rage_left() -> int:
	return _rage_left if rage_active() else 0

func rage_hits_left() -> int:
	return _rage_left

## Конец рывка — в бой с ближайшим (прибытие, истечение серии или срока)
func _rush_aggro() -> void:
	if not _rush_pending:
		return
	_rush_pending = false
	if state == State.DEAD or _panicked or retreating:
		return
	if state == State.ATTACKING and attack_target != null and is_instance_valid(attack_target):
		return
	var foe: Node3D = GameManager.unit_grid.best_enemy(self, RUSH_AGGRO_R, CROWD_PENALTY)
	if foe != null and is_instance_valid(foe) and foe is Unit and not (foe as Unit).is_dead():
		rush_aggro_count += 1
		command_attack(foe, true)
	else:
		rush_hot_count += 1
		_rush_hot_until_ms = Unit.game_ms() + int(RUSH_HOT_SEC * 1000.0)
		_aggro_timer = 0.0
		_wake_process()

## Прибежали — бег выключается сам (Unit._process_move): конец рывка
func _set_sprinting(on: bool) -> void:
	var was: bool = sprinting
	super._set_sprinting(on)
	if was and not on and _rush_pending:
		_rush_aggro()

func aggro_radius() -> float:
	if Unit.game_ms() < _rush_hot_until_ms:
		return RUSH_AGGRO_R
	return super.aggro_radius()

## Удары серии быстрые: доля обычной перезарядки; ветеранство срезает ещё
## (vet_rage_cd — общая ступень с мечником), но не ниже RAGE_CD_FLOOR
func _effective_cooldown() -> float:
	var c: float = super._effective_cooldown()
	if rage_active():
		c *= WALL_LIGHT_CD_MULT if _rage_light else maxf(_rage_cd - vet_rage_cd, RAGE_CD_FLOOR)
	return c

func _effective_speed() -> float:
	var s: float = super._effective_speed()
	if rage_active():
		# ярость на ~10 % быстрее простого рывка; рывок базы уже умножил шаг
		if _rush_on:
			return s
		return s * (WALL_LIGHT_SPEED_MULT if _rage_light else maxf(_rage_speed, rush_mult()))
	return s

## Напор в серии: продавливает и упёршихся; множитель — ПОСЛЕ потолка шага
## (разбор у Warrior._push_after_cap: до потолка избыток съедает clampf)
func _push_power() -> float:
	var p: float = super._push_power()
	if rage_active():
		p *= WALL_LIGHT_PUSH_MULT if _rage_light else _rage_push
	elif now_ms < _wall_push_until_ms:
		p *= WALL_LIGHT_PUSH_MULT
	return p

func _push_after_cap() -> float:
	var m: float = super._push_after_cap()
	if rage_active():
		m *= WALL_LIGHT_PUSH_MULT if _rage_light else _rage_push
	elif now_ms < _wall_push_until_ms:
		m *= WALL_LIGHT_PUSH_MULT
	return m

## Тихой строке нельзя спать до конца рывка: его конец разбирает визуальный тик
func _vis_extra_wake_ms() -> int:
	if _rush_pending and _rage_until_ms > 0:
		return _rage_until_ms
	return 0

func _process_can_sleep() -> bool:
	if _rush_pending or rage_active():
		return false
	return super._process_can_sleep()

func tick_visual(delta: float, frame: int = -1, anim_every: int = ANIM_EVERY,
		view_x: float = 0.0, view_z: float = 0.0, view_r2: float = INF,
		lerp_k: float = 1.0, mm_all: bool = true, prof: bool = false,
		fog_on: bool = true, cam_epoch: int = 0) -> void:
	# Конец рывка по СЕРИИ или СРОКУ (прибытие ловит _set_sprinting)
	if _rush_pending and not sprinting and not rage_active():
		_rush_aggro()
	super.tick_visual(delta, frame, anim_every, view_x, view_z, view_r2,
		lerp_k, mm_all, prof, fog_on, cam_epoch)

## Самозапуск: первый удар в ближнем бою запускает приём всему отряду, если
## узел открыт, приём включён и откат прошёл (как у мечника)
func _on_attack_fired(target: Node3D, damage: float) -> void:
	super._on_attack_fired(target, damage)
	if _Opt.rage_auto and squad_id > 0 and not rage_active():
		GameManager.squad_start_rage(squad_id, true)

## Кадр касания — по ленте двуручника, а не общий пехотный (150 мс)
func _hit_delay_ms() -> int:
	var base: int = super._hit_delay_ms()
	return HIT_FRAME_MS if base > 0 else 0

## ВЗМАХ: соседи главной цели в секторе перед бойцом. Один скан сетки на
## удар (как у туши), без аллокаций сверх ответа query_radius
func _after_melee_hit(tgt: Node3D, dmg: float, dir: Vector3) -> void:
	# Кузница (колонка D): +задетых и +доля урона соседям; читается раз на удар
	var smax: int = _sweep_max + int(GameManager.unit_bonus(faction, stat_id, "bonus_sweep_targets"))
	var sfrac: float = minf(_sweep_frac + GameManager.unit_bonus(faction, stat_id, "bonus_sweep_dmg"), 1.0)
	if smax <= 1 or state == State.DEAD:
		return
	var d0: Vector3 = Vector3(dir.x, 0.0, dir.z)
	if d0.length_squared() < 1e-6:
		d0 = _facing
	if d0.length_squared() < 1e-6:
		return
	d0 = d0.normalized()
	var mp: Vector3 = position if _local_xform else global_position
	var reach: float = attack_range + 0.8
	var picked: Array = []
	for n in GameManager.unit_grid.query_radius(mp, reach):
		if n == null or not is_instance_valid(n) or n == tgt:
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.faction == faction \
				or u.faction == Constants.FACTION_NEUTRAL:
			continue
		var up: Vector3 = u.position if u._local_xform else u.global_position
		var to := Vector3(up.x - mp.x, 0.0, up.z - mp.z)
		var dl: float = to.length()
		if dl > 0.01 and to.dot(d0) / dl < _sweep_cos:
			continue
		picked.append([dl, u])
	if picked.is_empty():
		return
	picked.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var hit_n: int = 0
	for row in picked:
		if hit_n >= smax - 1:
			break
		var v = row[1]
		if v == null or not is_instance_valid(v):
			continue
		var u2 := v as Unit
		if u2.is_dead():
			continue
		hit_n += 1
		u2.take_damage(dmg * sfrac, self)
		# Отброс взмаха снят под push_mass_only (письмо 13: «отлетают как мячики») —
		# задетые принимают удар, теснит масса отряда; число sweep_knockback в конфиге цело
		if _sweep_knock > 0.0 and not _OptSw.push_mass_only and is_instance_valid(u2) and not u2.is_dead():
			var up2: Vector3 = u2.position if u2._local_xform else u2.global_position
			var away := Vector3(up2.x - mp.x, 0.0, up2.z - mp.z)
			if away.length_squared() < 1e-4:
				away = d0
			u2.apply_knockback(away.normalized(), _sweep_knock, mp)
	if hit_n > 0:
		sweeps += 1
		swept_total += hit_n
		sweep_best = maxi(sweep_best, hit_n)

## Тяжёлая пехота — желанная цель конницы наравне с мечником
func cav_target_weight() -> float:
	return 1.4

func sep_radius() -> float:
	return SEP_MIN_DIST * 1.15

func _sfx_swing() -> String:
	return "sword_attack"

func _sfx_hit() -> String:
	return "sword_hit"
