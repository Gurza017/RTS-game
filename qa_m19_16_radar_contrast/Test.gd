extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 16: ИНДИКАТОР ИДУЩЕГО УЛУЧШЕНИЯ — ТЕМНЕЕ И ЧЁТЧЕ.
## Headless-часть (отрисовки нет): параметры слоя индикатора — затемнение
## невыполненного сектора не слабее 0.45 (было 0.26), размытие не шире 1.5 px
## (было 3 px в два кольца), в шейдере одно кольцо выборок. Что получилось на
## экране, мерит оконный Shot.tscn рядом (яркость сектора и читаемость значка).
## godot --headless --path . res://qa_m19_16_radar_contrast/Test.tscn -- nowait=1
const _Radar := preload("res://scripts/RadarProgress.gd")

func _init() -> void:
	STAND = "qa_m19_16_radar_contrast"

func _cases() -> void:
	var host := Control.new()
	host.size = Vector2(64, 64)
	main.hud.add_child(host)
	var r = _Radar.new()
	host.add_child(r)
	r.progress = 0.35
	await frames(3)
	var m: ShaderMaterial = r.get("_sq_mat")
	verdict("A0 индикатор — квадратный слой с шейдером", m != null, "")
	if m == null:
		return
	var dim: float = float(m.get_shader_parameter("dim"))
	var blur: float = float(m.get_shader_parameter("blur_px"))
	print("  затемнение сектора %.2f, размытие %.1f px" % [dim, blur])
	verdict("A1 невыполненный сектор затемнён не слабее 0.45 (было 0.26)", dim >= 0.45, "%.2f" % dim)
	verdict("A2 и не «чёрная кнопка» (не больше 0.58; 0.62 было жалобой 18.12)", dim <= 0.58, "%.2f" % dim)
	verdict("A3 размытие узкое, значок не съедает (≤ 1.5 px)", blur <= 1.5, "%.1f" % blur)
	var code: String = m.shader.code
	verdict("A4 в шейдере одно кольцо выборок (9 чтений экрана)", code.count("texture(screen_tex") == 9, "%d" % code.count("texture(screen_tex"))
	verdict("A5 сектор идёт по часовой от «двенадцати»: выполненная доля не закрашена", code.contains("if (t < progress)") and code.contains("discard"), "")
	host.queue_free()
