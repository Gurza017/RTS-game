extends Building
## ═════════════════════════════════════════════════════════════════════════════
## ПОЛЕВЫЕ УКРЕПЛЕНИЯ: КОЛЬЯ И ЕЖИ (ТЗ 22.12.2026, ручка field_works)
## ═════════════════════════════════════════════════════════════════════════════
## Строит рабочий обычным путём (панель построек). Своих пропускают, чужих
## ранят: всадник теряет разгон, останавливается и получает большой урон,
## пеший — замедляется и получает малый. Каждый удар стачивает укрепление.
## НЕПРОХОДИМОЙ СТЕНОЙ НЕ СЛУЖАТ НАМЕРЕННО: стена из кольев запирала бы дороги
## ИИ и орды, и их отряды встали бы навсегда. Числа — unit_stats_config.BUILDINGS.
const _UCfgF := preload("res://scripts/unit_stats_config.gd")
const TICK_MS := 200
const RETRY_MS := 1500

var work_id: String = "stakes"
var _next_ms: int = 0
var _hit_at: Dictionary = {}       # номер узла бойца → когда можно ранить снова, мс
## Стендам
var hits: int = 0
var cav_stops: int = 0

func _ready() -> void:
	building_id = work_id
	sprite_path = ""
	is_dropoff = false
	max_health = _UCfgF.building_stat(work_id, "max_hp", 300.0)
	build_size = _UCfgF.building_size(work_id, Vector3(2.4, 1.2, 1.4))
	display_name = String(_UCfgF.building_cfg(work_id).get("name", "Колья"))
	super._ready()
	set_process(true)

func _needs_tick() -> bool:
	return true

## Обломки рассыпаются: пепелища у кольев нет
func spawn_ruin() -> Node3D:
	return null

func _process(delta: float) -> void:
	super._process(delta)
	if _dead or GameManager.net_puppet:
		return
	var now: int = Unit.game_ms()
	if now < _next_ms:
		return
	_next_ms = now + TICK_MS
	_tick_spikes(now)

func _tick_spikes(now: int) -> void:
	var cfg: Dictionary = _UCfgF.building_cfg(work_id)
	var hx: float = build_size.x * 0.5 + 0.7
	var hz: float = build_size.z * 0.5 + 0.7
	for n in GameManager.unit_grid.query_radius(global_position, maxf(hx, hz) + 0.5):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.garrisoned or u is Worker:
			continue
		if int(u.faction) == faction or Constants.allied(faction, int(u.faction)):
			continue
		var p: Vector3 = u.global_position
		if absf(p.x - global_position.x) > hx or absf(p.z - global_position.z) > hz:
			continue
		var id: int = u.get_instance_id()
		if now < int(_hit_at.get(id, 0)):
			continue
		_hit_at[id] = now + RETRY_MS
		hits += 1
		var cav: bool = u.is_cavalry()
		if cav:
			cav_stops += 1
			u.is_charging = false
			u._charge_ready = false
			u.no_charge_until_ms = maxi(u.no_charge_until_ms, Unit.now_ms + 3000)
			u.velocity = Vector3.ZERO
		u.apply_slow(float(cfg.get("spike_slow", 0.5)), 1.5)
		u.take_damage(float(cfg.get("spike_dmg_cav" if cav else "spike_dmg", 10.0)), self)
		take_damage(float(cfg.get("spike_wear", 12.0)), null)
		if _dead:
			return
	if _hit_at.size() > 200:
		_hit_at.clear()
