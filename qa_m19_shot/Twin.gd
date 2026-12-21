extends "res://qa_m19_shot/Store.gd"
## ТЗ 19.12.2026 — оконный снимок: башня 3-й ступени с двумя баллистами, враги
## с двух сторон (ложа смотрят в разные стороны). Вердиктов нет.
## godot --path . res://qa_m19_shot/Twin.tscn --audio-driver Dummy --windowed -- nowait=1 out=<папка>
func _init() -> void:
	STAND = "qa_m19_shot_twin"

func _cases() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="):
			_out = String(a).substr(4)
	DirAccess.make_dir_recursive_absolute(_out)
	if GameManager.fog != null:
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	GameManager.truce_override = 0
	var at: Vector3 = flat_spot(80.0, 50.0) + Vector3(40, 0, 25)
	var tw := _bld("res://scripts/Tower.gd", P, at) as Castle
	await frames(6)
	tw.call("apply_tower_kind", "ballista")
	await frames(4)
	tw.call("fort_apply", 3)
	await frames(6)
	for side in [-1.0, 1.0]:
		for i in range(6):
			var u: Unit = _unit("warrior", E, at + Vector3(side * 15.0 + float(i % 3), 0, 3.0 + float(i / 3)))
			u.set_tick(false)
	await _look(at, 14.0)
	await gsec(3.0)
	await _snap("t01_twin_aim")
	await gsec(5.0)
	await _snap("t02_twin_after_shot")
