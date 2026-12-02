extends RefCounted

## ═══════════════════════════════════════════════════════════════════════════
## УЧЁТ «МОЛЧАЩИХ» ЛУЧНИКОВ ДЛЯ qa_archer_assault (ТЗ 23.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Поверх общего учёта qa_am_archers_mass/Diag (эпизод молчания = враг в
## дальности дольше перезарядки + 2.5 с, выстрела нет; враг за глухим лесом не
## считается): здесь — МНОЖЕСТВО стрелков, хоть раз молчавших, и для каждого —
## снимок причины в момент первого эпизода (состояние, цель, src, залп, [A]).
## Доля молчащих = молчавшие / стрелки, у которых враг был в дальности.

const _Diag := preload("res://qa_am_archers_mass/Diag.gd")

var diag = null
var _had_can: Dictionary = {}     # iid → у стрелка был враг в дальности
var silent: Dictionary = {}       # iid → снимок причины первого эпизода
var silent_ms: int = 0

func _init(archers: Array) -> void:
	diag = _Diag.new()
	for a in archers:
		diag.archers.append(a)
	var cd: float = 3.0
	if not archers.is_empty():
		cd = float((archers[0] as Unit).attack_cooldown)
	diag.silent_ms = int(cd * 1000.0) + 2500
	silent_ms = diag.silent_ms

var _all: Array = []
var downed_samples := 0    # стрелко-тактов «лежит/оглушён/паника» — не судятся

func sample(foes: Array, blds: Array) -> void:
	# Сбитый с ног, оглушённый (дубина тролля, таран) или в панике (бежит
	# врассыпную) стрелять не может по правилам боя — это не молчание. Такт ему не судится, отсчёт — заново
	if _all.is_empty():
		_all = diag.archers.duplicate()
	var nm: int = Unit.game_ms()
	var up: Array = []
	for a in _all:
		if a == null or not is_instance_valid(a):
			continue
		var u := a as Unit
		if u._down_until_ms > nm or u._stun_until_ms > nm or u._panicked:
			downed_samples += 1
			var iid0: int = u.get_instance_id()
			diag._can_since.erase(iid0)
			diag._ep_done.erase(iid0)
			continue
		up.append(a)
	diag.archers = up
	diag.sample(foes, blds)
	for iid in diag._can_since:
		_had_can[iid] = true
	for iid in diag._ep_done:
		if silent.has(iid):
			continue
		var u = instance_from_id(int(iid))
		if u == null or not is_instance_valid(u):
			continue
		silent[iid] = "%s отр %d %s" % [String((u as Node).name), (u as Unit).squad_id, _Diag.reason(u as Unit)]
		if _trace.size() < TRACE_N:
			_trace[iid] = 12
	# Трасса первых молчащих: 12 тактов по 0.5 с — внутренние ворота тика
	for iid in _trace.keys():
		var left: int = int(_trace[iid])
		var u2 = instance_from_id(int(iid))
		if left <= 0 or u2 == null or not is_instance_valid(u2) or (u2 as Unit).is_dead():
			_trace.erase(iid)
			continue
		_trace[iid] = left - 1
		print("      ТРАССА %s: %s" % [String((u2 as Node).name), gates(u2 as Unit)])

const TRACE_N := 4
var _trace: Dictionary = {}

## Внутренние ворота тика бойца — чем занят молчащий
static func gates(u: Unit) -> String:
	var nm: int = Unit.game_ms()
	var at = u.attack_target
	var td := -1.0
	if at != null and is_instance_valid(at):
		var tp: Vector3 = (at as Node3D).global_position
		td = Vector2(tp.x - u.global_position.x, tp.z - u.global_position.z).length()
	var need := -1
	if u._soa >= 0 and u._soa < GameManager.atk_need.size():
		need = int(GameManager.atk_need[u._soa])
	return "st=%s d=%.1f t=%.2f snz=%s down=%s stun=%s fling=%s tr=%.2f rear=%s/%s/%s mat=%s need=%d pend=%d hes=%s tick=%s/%s sleep=%s lock=%s forced=%s eng=%s src=%s" % [
		_Diag.state_name(u.state), td, u._attack_timer, str(u._atk_snooze),
		str(u._down_until_ms > nm), str(u._stun_until_ms > nm), str(u._fling_vel.length() > 0.0), u._tr_left,
		str(u._rear_press), str(u._auto_pilot), str(u._rear_line), str(u._matrix_driven), need,
		u._hit_pend_ms, str(u._hesitate_until_ms > nm), str(u.tick_on), str(u.is_physics_processing()),
		str(u._phys_asleep), str(u.target_lock), str(u._attack_is_forced), str(u._engaged_once), u.dbg_src.substr(0, 60)] 		+ _scan_note(u)

## Что отвечает скан бойца прямо сейчас (для трассы)
static func _scan_note(u: Unit) -> String:
	var n = u._find_nearest_enemy_in_range(u.attack_range, "diag")
	var s := "нет"
	if n != null:
		s = "%s в %.1f" % [String(n.name), Vector2(n.global_position.x - u.global_position.x, n.global_position.z - u.global_position.z).length()]
	return " | скан=%s aggro_t=%.2f idle_wait=%s radar_ph=%d fnext=%d/%d stance=%s" % [s, u._aggro_timer, str(u._idle_wait),
		int(GameManager.squad_radar_phase(u.squad_id)), Unit.forest_next_hits, Unit.forest_next_none, u.stance]

func engaged_n() -> int:
	return _had_can.size()

func silent_frac() -> float:
	return float(silent.size()) / float(maxi(_had_can.size(), 1))

func report(title: String, max_lines: int = 24) -> void:
	diag.report(title)
	print("    стрелков с врагом в дальности %d, из них молчавших > %.1f с — %d (%.0f %%)" % [
		_had_can.size(), float(silent_ms) * 0.001, silent.size(), silent_frac() * 100.0])
	var k := 0
	for iid in silent:
		if k >= max_lines:
			print("      … ещё %d" % (silent.size() - k))
			break
		print("      МОЛЧАЛ: %s" % String(silent[iid]))
		k += 1
