extends Node
## ═══════════════════════════════════════════════════════════════════════════
## РАСПОРЯДИТЕЛЬ ОБОРОНЫ (ТЗ 04.12.2026, блоки 2–3)
## ═══════════════════════════════════════════════════════════════════════════
## Один узел на партию (Main._ready). Все три работы редкие и стоят под ручками;
## при выключенных ручках такт выходит на первой строке.
##
##   roof_auto_seat  — раз в AUTO_SEAT_SEC: свободный отряд лучников ИГРОКА,
##                     стоящий без дела в AUTO_SEAT_R от своей башни/крепости с
##                     пустым местом на крыше, сам идёт на крышу (обычный
##                     request_garrison(..., manual = true) — тот же путь, что
##                     ПКМ игрока). «Без дела» — отряд не в бою, не идёт в
##                     замок, и ВСЕ живые бойцы стоят в покое без цели: отряд,
##                     которому игрок дал приказ, не перехватывается
##   tower_2a        — авторемонт башен (узел вкладки «Башни»): раз в
##                     REPAIR_STEP_SEC, если REPAIR_QUIET_SEC без урона
##   research_finished — пересчёт запаса и роста башен стороны (TowerTech)
const _Opt := preload("res://scripts/perf_config.gd")
const _TT := preload("res://scripts/defense/TowerTech.gd")
const _Clock := preload("res://scripts/GameClockStep.gd")

const AUTO_SEAT_SEC := 2.0
const AUTO_SEAT_R := 28.0
const REPAIR_STEP_SEC := 0.5

var _clock = _Clock.new()
var _seat_t: float = 0.0
var _rep_t: float = 0.0
## Стендам: сколько отрядов посажено автоматом и сколько HP восстановлено
var auto_seated: int = 0
var repaired_hp: float = 0.0

func _ready() -> void:
	if not GameManager.research_finished.is_connected(_on_research):
		GameManager.research_finished.connect(_on_research)

func _exit_tree() -> void:
	if GameManager.research_finished.is_connected(_on_research):
		GameManager.research_finished.disconnect(_on_research)

func _process(_delta: float) -> void:
	var dt: float = _clock.step()
	if _Opt.roof_auto_seat:
		_seat_t -= dt
		if _seat_t <= 0.0:
			_seat_t = AUTO_SEAT_SEC
			auto_seat_pass(Constants.FACTION_PLAYER)
	if _Opt.forge_tower_tab or _Opt.bld_auto_repair:
		_rep_t -= dt
		if _rep_t <= 0.0:
			var step: float = REPAIR_STEP_SEC - _rep_t
			_rep_t = REPAIR_STEP_SEC
			repair_pass(step)

func _on_research(faction: int, upgrade_id: String) -> void:
	if not upgrade_id.begins_with("tower_"):
		return
	for b in get_tree().get_nodes_in_group(Constants.building_group(faction)):
		if is_instance_valid(b) and b.has_method("tech_refresh") and not (b as Building).is_dead():
			b.call("tech_refresh")

## Постройки стороны с крышей, на которую сейчас можно сесть лучникам
func _seat_hosts(faction: int) -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(faction)):
		if not is_instance_valid(b) or not (b is Castle):
			continue
		var c := b as Castle
		if c.is_dead() or c.get("_roof") == null:
			continue
		var bid: String = c.building_id
		if bid != "tower" and bid != "castle":
			continue
		if not c.garrison_accepts("archer"):
			continue
		var roof_in: int = int(c._roof.squads())
		for sid in c._incoming:
			if bool(c._incoming_roof.get(sid, false)):
				roof_in += 1
		if roof_in < c.roof_squads_max():
			out.append(c)
	return out

## Свободен ли отряд для автопосадки (см. шапку)
func _squad_idle(sid: int, sq: Dictionary) -> bool:
	if sq.has("to_castle") or GameManager.squad_in_combat(sid):
		return false
	var mem: Array = sq.get("members", [])
	var alive := 0
	for raw in mem:
		if raw == null or not is_instance_valid(raw):
			continue
		var u := raw as Unit
		if u.is_dead() or u.garrisoned:
			continue
		if u.state != Unit.State.IDLE or u.attack_target != null or u.target_lock:
			return false
		alive += 1
	return alive > 0

func auto_seat_pass(faction: int) -> int:
	var hosts: Array = _seat_hosts(faction)
	if hosts.is_empty():
		return 0
	var n := 0
	var r2: float = AUTO_SEAT_R * AUTO_SEAT_R
	for sid in GameManager.squads.keys():
		if hosts.is_empty():
			break
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq.get("faction", -1)) != faction or GameManager.squad_type(int(sid)) != "archer":
			continue
		var cxz: Vector2 = GameManager.squad_centre_xz(int(sid))
		if not cxz.is_finite():
			continue
		# Ближайшая постройка со свободной крышей
		var best: Castle = null
		var best_d2: float = r2
		for h in hosts:
			var p: Vector3 = (h as Castle).global_position
			var d2: float = Vector2(p.x - cxz.x, p.z - cxz.y).length_squared()
			if d2 <= best_d2:
				best_d2 = d2
				best = h
		if best == null or not _squad_idle(int(sid), sq):
			continue
		if best.request_garrison(int(sid), false, true):
			n += 1
			auto_seated += 1
			hosts = _seat_hosts(faction)
	return n

func repair_pass(step: float) -> void:
	var now: int = Unit.game_ms()
	for f in Constants.human_sides():
		for b in get_tree().get_nodes_in_group(Constants.building_group(int(f))):
			if not is_instance_valid(b):
				continue
			var t := b as Building
			if t == null or t.is_dead() or t.current_health >= t.max_health:
				continue
			# Все постройки (bld_auto_repair), недострой и руины — нет
			if t.building_id.is_empty() or t.is_in_group("construction_sites"):
				continue
			var frac: float = _TT.repair_frac_sec(t)
			if frac <= 0.0 or now - t.last_hit_ms < int(_TT.repair_quiet_sec(t) * 1000.0):
				continue
			var add: float = minf(t.max_health * frac * step, t.max_health - t.current_health)
			t.current_health += add
			repaired_hp += add
			t._update_hp_bar()
