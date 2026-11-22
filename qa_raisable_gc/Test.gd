extends Node

## СТЕНД «УТЕЧКА ТЕЛ БЕЗ МОНАХА» (ТЗ 15.11.2026, аудит .exe: объекты 24.9 → 95 тыс.)
## Реестр тел к подъёму (CorpseRenderer._raisable) и кучи (_piles) чистились
## только чтением монаха. Стенд кладёт в оба 20 000 снятых тел (index = -1,
## как после вытеснения потолком) и меряет: размер реестра и прирост объектов
## движка. A/B — knob=raisable_gc:0.

const _Opt := preload("res://scripts/perf_config.gd")
const _CR := preload("res://scripts/CorpseRenderer.gd")
var _fails := 0

func verdict(name: String, ok: bool, extra: String = "") -> void:
	if not ok:
		_fails += 1
	print("  ВЕРДИКТ %s: %s  — %s" % [name, "ПРОШЛО" if ok else "НЕ ПРОШЛО", extra])

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a) == "knob=raisable_gc:0":
			_Opt.raisable_gc = false
			print("  ручка perf_config.raisable_gc = false")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился")
		get_tree().quit())
	call_deferred("_run")

func _run() -> void:
	print("СТЕНД qa_raisable_gc (raisable_gc=%s)" % str(_Opt.raisable_gc))
	var cr = _CR.new()
	var obj0: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	for i in range(20000):
		var c = _CR.Corpse.new()
		c.faction = Constants.FACTION_PLAYER
		c.index = -1
		c.pos = Vector3(float(i % 400), 0.0, float(i / 400))
		cr._raisable_add(c)
		cr._pile_push(c)
	var held: int = (cr._raisable.get(Constants.FACTION_PLAYER, []) as Array).size()
	var piled := 0
	for k in cr._piles:
		piled += (cr._piles[k] as Array).size()
	var dobj: int = int(Performance.get_monitor(Performance.OBJECT_COUNT)) - obj0
	print("  реестр держит %d, в кучах %d, прирост объектов %+d" % [held, piled, dobj])
	verdict("A1 реестр к подъёму не копит снятые тела", held <= _CR.RAISABLE_GC_MIN * 2, "держит %d из 20000" % held)
	verdict("A2 кучи не копят снятые тела", piled <= _CR.PILE_GC_EVERY, "в кучах %d" % piled)
	verdict("A3 объекты движка не растут на число тел", dobj < 5000, "прирост %+d" % dobj)
	print("провалов: %d" % _fails)
	get_tree().quit()
