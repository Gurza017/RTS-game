extends "res://qa_ai_loop/Smoke.gd"
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «КРАСНЫЙ НЕ ЛЕЗЕТ НА БАЗУ ИГРОКА» НА СЕЙВЕ ВЛАДЕЛЬЦА (ТЗ 28.11.2026)
## ═══════════════════════════════════════════════════════════════════════════
## В дыме qa_ai_loop/Smoke у игрока нет крепости — правило ai_res_keepout там
## не включается. Зонд грузит слот (сейв партии, где красный ставил склад у
## крепости игрока), гонит ×4 игровые минуты и раз в минуту печатает аудит
## красного из Smoke.gd: ближайшие к крепости игрока склад/стройка/жила
## рабочего, форпосты у брода и рудников, раскладку пачек штаба.
##   <godot> --headless --path . res://qa_red_keep/Probe.tscn -- nowait=1 slot=4 minutes=10 [knob=…]
const _Save := preload("res://scripts/SaveLoadManager.gd")
var slot := 4
var is_driver := false
var _c0 := -1.0
var _wall0 := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wall0 = Time.get_ticks_msec()
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("minutes="): SMOKE_MIN = float(s.substr(8))
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот не загружен — ", err)
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_red_keep/Probe.gd").new()
	drv.set("is_driver", true)
	drv.set("SMOKE_MIN", SMOKE_MIN)
	get_tree().root.add_child.call_deferred(drv)

func _process(_d: float) -> void:
	if not is_driver or _done:
		return
	if Time.get_ticks_msec() - _wall0 > 2400000:
		print("  СТОРОЖ: зонд не завершился")
		_finish()
		return
	if GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	main = GameManager.main
	if not main.is_playing() if main.has_method("is_playing") else false:
		return
	var clock: float = float(main._match_clock)
	if _c0 < 0.0:
		_c0 = clock
		Engine.physics_ticks_per_second = 60 * TICKS_MULT
		Engine.max_physics_steps_per_frame = 8 * TICKS_MULT
		Engine.time_scale = float(TICKS_MULT)
		print("  зонд qa_red_keep: слот %d, часы партии %.0f с, %.0f минут ×%d" % [slot, clock, SMOKE_MIN, TICKS_MULT])
		return
	var m: int = int((clock - _c0) / 60.0)
	if m != _last_min:
		_last_min = m
		var eai = main.enemy_ai
		print("  [%2d мин] игрок: %d б/%d зд · ИИ: %d б/%d зд · орда: %d б" % [
			m, _count("player_units"), _bld("player_buildings"),
			_count("enemy_units"), _bld("enemy_buildings"), _count("goblin_units")])
		if eai != null:
			_red_audit(eai, m)
	if main.enemy_ai != null:
		_box_audit(main.enemy_ai)
	if clock - _c0 >= SMOKE_MIN * 60.0:
		_finish()
