extends "res://qa_lib/Base.gd"
## МАТРИЦА 21.12.2026, правка 4: МАСШТАБ 3D-ОТРИСОВКИ (ручка render_scale_3d,
## F4 — render_scale_hotkey / render_scale_alt).
## Живой бой Alfa 2.3: отрисовка — около 8 мс из 25; половина разрешения дала
## +10 FPS. Ручка уменьшает только 3D-буфер, интерфейс рисуется в полном размере.
##   A — по умолчанию 100 % (игра как была);
##   B — ручка ставит масштаб окну, режим — билинейный;
##   C — F4 переключает 100 % ↔ render_scale_alt и обратно; с выключенной ручкой клавиши — нет;
##   D — размер окна и холста интерфейса от масштаба не меняется.
## Картинку судит глаз: в партии нажать F4 (в заголовке окна — текущий процент).
## godot --headless --path . res://qa_m20_04_render_scale/Test.tscn -- nowait=1

func _init() -> void:
	STAND = "qa_m20_04_render_scale"

func _key_f4() -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_F4
	e.pressed = true
	GameManager._unhandled_key_input(e)

func _cases() -> void:
	var root: Window = get_tree().root
	var size0: Vector2i = root.size
	var cs0: Vector2i = root.content_scale_size
	var was_scale: float = _Opt.render_scale_3d
	var was_key: bool = _Opt.render_scale_hotkey
	var was_alt: float = _Opt.render_scale_alt
	verdict("A по умолчанию масштаб 3D — 100 %", is_equal_approx(_Opt.render_scale_3d, 1.0) and is_equal_approx(root.scaling_3d_scale, 1.0),
		"ручка %.2f, окно %.2f" % [_Opt.render_scale_3d, root.scaling_3d_scale])
	GameManager._apply_render_scale(0.75)
	await frames(3)
	verdict("B ручка ставит масштаб окну (0.75, билинейный)",
		is_equal_approx(root.scaling_3d_scale, 0.75) and root.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR,
		"окно %.2f" % root.scaling_3d_scale)
	verdict("D размер окна и холста интерфейса не изменился", root.size == size0 and root.content_scale_size == cs0,
		"%s / %s" % [str(root.size), str(root.content_scale_size)])
	GameManager._apply_render_scale(0.1)
	verdict("B2 масштаб зажат снизу (не меньше 0.25)", root.scaling_3d_scale >= 0.25 - 0.001, "%.2f" % root.scaling_3d_scale)
	GameManager._apply_render_scale(1.0)
	_Opt.render_scale_hotkey = true
	_Opt.render_scale_alt = 0.75
	_key_f4()
	var s1: float = root.scaling_3d_scale
	_key_f4()
	var s2: float = root.scaling_3d_scale
	verdict("C F4 переключает 100 % → 75 % → 100 %", is_equal_approx(s1, 0.75) and is_equal_approx(s2, 1.0), "%.2f → %.2f" % [s1, s2])
	_Opt.render_scale_hotkey = false
	_key_f4()
	verdict("C2 с выключенной ручкой клавиши F4 масштаб не трогает", is_equal_approx(root.scaling_3d_scale, 1.0), "%.2f" % root.scaling_3d_scale)
	_Opt.render_scale_hotkey = was_key
	_Opt.render_scale_alt = was_alt
	_Opt.render_scale_3d = was_scale
	GameManager._apply_render_scale(was_scale)
