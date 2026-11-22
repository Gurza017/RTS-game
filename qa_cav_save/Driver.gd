extends "res://qa_cav_save/Probe.gd"
## Ведёт зонд после смены сцены: часы игры, выборка раз в секунду, выход
var probe = null
var _t0: float = -1.0
var _next: float = 0.0
var _am_done := false
var _wall0: int = 0

func _ready() -> void:
	probe = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()

func _physics_process(_d: float) -> void:
	if probe == null or GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	if Engine.time_scale != probe.speed:
		Engine.time_scale = probe.speed
	var t: float = Unit.game_sec
	if _t0 < 0.0:
		_t0 = t
		_next = t + 1.0
		print("ЗОНД: сейв загружен, конницы %d" % probe.cavalry().size())
		return
	if probe.am and not _am_done and t - _t0 > 5.0:
		_am_done = true
		var n := 0
		for c in probe.cavalry():
			var u: Unit = c
			if u.faction != Constants.FACTION_PLAYER:
				continue
			var foes: Array = probe.foes_of(u.faction)
			var best := INF
			var bf: Unit = null
			for e in foes:
				var d: float = u.global_position.distance_to((e as Unit).global_position)
				if d < best:
					best = d
					bf = e
			if bf != null:
				u.command_attack(bf, true)
				n += 1
		print("ЗОНД: атака конницей игрока: %d" % n)
	if t >= _next:
		_next += 1.0
		probe.sample(t - _t0)
		probe.sample_walk(t - _t0)
	if t - _t0 >= probe.sec or Time.get_ticks_msec() - _wall0 > int(probe.sec * 1000.0 * 4.0 / maxf(probe.speed, 0.25)) + 120000:
		probe.report()
		get_tree().quit()
