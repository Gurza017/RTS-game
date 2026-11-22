extends "res://qa_mass_am/Probe.gd"
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД «ЗАТОР У БРОДА» НА МАССОВОЙ СЦЕНЕ (qa_mass_ford + измеритель затора)
## ═══════════════════════════════════════════════════════════════════════════
## Та же сцена и те же измерители, что qa_mass_ford/Probe (люди [A] через брод,
## орда штатной волной вожака навстречу), плюс раз в 10 с строка JamMeter:
## бойцов на своём берегу / в русле / перешло, отрядов «стоит у входа» и разбор
## стоящих на своём берегу (dump=t1,t2).
## Запуск: godot --headless --path . res://qa_ford_jam/Mass.tscn -- seed=7
##   [mul=2.4] [speed=1] [sec=240] [dump=60,120] [knob=имя:значение]

var _jm = null
var _jm_t := 0.0
var _jm_dumps: Array = [60, 120]

func _init() -> void:
	SCN = "ford"
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("dump="):
			_jm_dumps = []
			for s in String(a).substr(5).split(","):
				_jm_dumps.append(int(s))

func _sample(dt: float) -> void:
	super._sample(dt)
	if _jm == null:
		_jm = load("res://qa_ford_jam/JamMeter.gd").new()
		_jm.setup(main, sc, _h_units, _h_sids, _g_units)
	_jm_t += dt
	if _jm_t >= 5.0 - 0.001:
		_jm_t = 0.0
		var t: float = roundf(_t)
		_jm.sample(t)
		if int(t) % 10 == 0:
			_jm.line(t)
		if _jm_dumps.has(int(t)):
			_jm.dump(t, true)

func _finish() -> void:
	if not _done and _jm != null:
		_jm.dump(_t, true)
		_jm.summary("mass seed=%d mul=%.1f" % [SEED, MUL])
	super._finish()
