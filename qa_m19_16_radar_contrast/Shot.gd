extends "res://qa_lib/Base.gd"
## ТЗ 19.12.2026, правка 16 — ОКОННЫЙ ЗАМЕР ИНДИКАТОРА (headless шейдеры не
## компилирует). Три одинаковых значка на подложке кнопки: чистый, с
## индикатором (как в игре) и с прежними числами (затемнение 0.26, размытие
## 3 px). Меряется по снимку: во сколько раз невыполненный сектор темнее
## чистого значка и насколько сохранился рисунок (корреляция пикселей сектора
## с чистым значком и доля сохранённых перепадов). Выполненная доля — без изменений.
## godot --path . res://qa_m19_16_radar_contrast/Shot.tscn --audio-driver Dummy --windowed -- nowait=1 out=<папка>
const _Radar := preload("res://scripts/RadarProgress.gd")
const SZ := 128
var _out := "user://m19_shot"

func _init() -> void:
	STAND = "qa_m19_16_radar_shot"

func _cell(layer: CanvasLayer, x: float, tex: Texture2D, radar: bool, dim: float = -1.0, blur: float = -1.0) -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.16, 0.20, 0.30)
	bg.position = Vector2(x, 260)
	bg.size = Vector2(SZ, SZ)
	layer.add_child(bg)
	var ic := TextureRect.new()
	ic.texture = tex
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ic.size = Vector2(SZ, SZ)
	bg.add_child(ic)
	if radar:
		var r = _Radar.new()
		bg.add_child(r)
		r.progress = 0.35
		if dim >= 0.0:
			await frames(2)
			var m: ShaderMaterial = r.get("_sq_mat")
			m.set_shader_parameter("dim", dim)
			m.set_shader_parameter("blur_px", blur)

func _lum(c: Color) -> float:
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b

## Невыполненный сектор при 35 %: вся левая половина квадрата. Возвращает
## [средняя яркость, корреляция с чистым значком, доля сохранённых перепадов]
func _measure(img: Image, x: int, x_clean: int) -> Array:
	var a: Array = []
	var b: Array = []
	var ea := 0.0
	var eb := 0.0
	for yy in range(264, 260 + SZ - 4):
		for xx in range(4, SZ / 2 - 4):
			var la: float = _lum(img.get_pixel(x + xx, yy))
			var lb: float = _lum(img.get_pixel(x_clean + xx, yy))
			a.append(la)
			b.append(lb)
			ea += absf(la - _lum(img.get_pixel(x + xx + 1, yy)))
			eb += absf(lb - _lum(img.get_pixel(x_clean + xx + 1, yy)))
	var ma := 0.0
	var mb := 0.0
	for i in range(a.size()):
		ma += float(a[i])
		mb += float(b[i])
	ma /= float(a.size())
	mb /= float(b.size())
	var sab := 0.0
	var saa := 0.0
	var sbb := 0.0
	for i in range(a.size()):
		var da: float = float(a[i]) - ma
		var db: float = float(b[i]) - mb
		sab += da * db
		saa += da * da
		sbb += db * db
	var corr: float = sab / maxf(sqrt(saa * sbb), 1e-9)
	# Перепады сравниваются с поправкой на само затемнение (ma / mb)
	var keep: float = (ea / maxf(eb, 1e-9)) / maxf(ma / maxf(mb, 1e-9), 1e-9)
	return [ma, mb, corr, keep]

func _cases() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="):
			_out = String(a).substr(4)
	DirAccess.make_dir_recursive_absolute(_out)
	main.set_process(false)
	var layer := CanvasLayer.new()
	layer.layer = 120
	add_child(layer)
	var back := ColorRect.new()
	back.color = Color(0.07, 0.08, 0.10)
	back.position = Vector2(180, 220)
	back.size = Vector2(700, 210)
	layer.add_child(back)
	var tex: Texture2D = load("res://assets/ui/icons_new/battle_axe.png")
	await _cell(layer, 220, tex, false)
	await _cell(layer, 420, tex, true)
	await _cell(layer, 620, tex, true, 0.26, 3.0)
	await frames(6)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var p: String = "%s/radar_contrast.png" % _out
	img.get_region(Rect2i(180, 220, 700, 210)).save_png(p)
	print("СНИМОК ", ProjectSettings.globalize_path(p))
	var now: Array = _measure(img, 420, 220)
	var was: Array = _measure(img, 620, 220)
	print("  СЕЙЧАС: яркость сектора %.3f против %.3f у чистого значка (%.0f %%), рисунок: корреляция %.2f, перепадов сохранено %.0f %%" % [
		now[0], now[1], 100.0 * float(now[0]) / float(now[1]), now[2], 100.0 * float(now[3])])
	print("  БЫЛО (0.26 / 3 px, одно кольцо): яркость %.3f (%.0f %%), корреляция %.2f, перепадов %.0f %%" % [
		was[0], 100.0 * float(was[0]) / float(was[1]), was[2], 100.0 * float(was[3])])
	verdict("B1 невыполненный сектор заметно темнее: ≤ 55 %% яркости чистого значка", float(now[0]) <= 0.55 * float(now[1]), "%.0f %%" % (100.0 * float(now[0]) / float(now[1])))
	verdict("B2 и темнее прежнего не меньше чем в 1.4 раза", float(was[0]) >= 1.4 * float(now[0]), "%.3f против %.3f" % [was[0], now[0]])
	verdict("B3 значок под сектором читается: рисунок совпадает с чистым (корреляция ≥ 0.9)", float(now[2]) >= 0.9, "%.2f" % float(now[2]))
	verdict("B4 рисунок чётче прежнего (перепадов сохранено больше)", float(now[3]) > float(was[3]), "%.0f %% против %.0f %%" % [100.0 * float(now[3]), 100.0 * float(was[3])])
	# Выполненная доля (правый верхний квадрант) — значок без изменений
	var diff := 0.0
	for yy in range(264, 260 + SZ / 2 - 4):
		for xx in range(SZ / 2 + 4, SZ - 4):
			diff = maxf(diff, absf(_lum(img.get_pixel(420 + xx, yy)) - _lum(img.get_pixel(220 + xx, yy))))
	verdict("B5 выполненная доля — значок как есть", diff < 0.02, "%.3f" % diff)
