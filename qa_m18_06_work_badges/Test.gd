extends "res://qa_lib/Base.gd"
## МАТРИЦА 18.12.2026, правка 6: ЗНАЧОК ЗАКАЗА НАД ЗДАНИЕМ — ТОТ ЖЕ, ЧТО В ПАНЕЛИ.
## Найм: над бараками — пехота, над крепостью — рыцари, над конюшней — конь
## (портрет кнопки найма), доля = ход найма. Улучшение вытесняет найм, найм
## улучшение — нет. Отмена снимает значок. Ручка выкл. — найма над зданием нет.
## godot --headless --path . res://qa_m18_06_work_badges/Test.tscn -- nowait=1
const _NI := preload("res://scripts/ui/NewIcons.gd")

func _init() -> void:
	STAND = "qa_m18_06_work_badges"

func _job(b: Building) -> Array:
	for j in main.work_badges.jobs_of(P):
		if (j as Array)[0] == b:
			return j
	return []

func _hire(tag: String, b: Building, uid: String) -> void:
	var ok: bool = b.train_from_config(uid)
	await gsec(1.0)
	var j: Array = _job(b)
	var want: String = _NI.unit_icon(uid)
	verdict("%s: найм «%s» — над зданием портрет кнопки найма" % [tag, uid],
		ok and not j.is_empty() and String(j[1]) == want and want != "" and float(j[2]) > 0.0,
		"значок «%s», доля %s" % [String(j[1]) if not j.is_empty() else "", str(j[2]) if not j.is_empty() else "-"])
	while not b.production_queue.is_empty():
		b.cancel_order_at(0)
	await frames(2)
	verdict("%s: отмена — значка нет" % tag, _job(b).is_empty(), "")

func _cases() -> void:
	print("\n═════ A. Найм над зданиями ═════")
	var bar := _bld("res://scripts/Barracks.gd", P, Vector3(120, 0, 120)) as Castle
	var keep := _bld("res://scripts/Castle.gd", P, Vector3(160, 0, 130)) as Castle
	var st := _bld("res://scripts/Stable.gd", P, Vector3(200, 0, 120))
	await frames(6)
	await _hire("A1 бараки", bar, "spearman")
	await _hire("A2 крепость", keep, "warrior")
	await _hire("A3 конюшня", st, "horseman")

	print("\n═════ B. Улучшение важнее найма ═════")
	bar.train_from_config("spearman")
	await gsec(0.5)
	var j1: Array = _job(bar)
	# Оборона в общей очереди ждёт найма — над зданием по-прежнему найм
	bar.def_start()
	await frames(4)
	var j2: Array = _job(bar)
	verdict("B1 оборона в очереди за наймом — над зданием найм", not j2.is_empty()
		and String(j2[1]) == _NI.unit_icon("spearman"), String(j2[1]) if not j2.is_empty() else "")
	bar.cancel_order_at(0)
	await frames(4)
	var j3: Array = _job(bar)
	verdict("B2 найм снят, оборона пошла — над зданием «стены»", not j3.is_empty()
		and String(j3[1]) == _NI.upg_icon("def", "", bar), String(j3[1]) if not j3.is_empty() else "")
	bar.train_from_config("spearman")
	await frames(4)
	var j4: Array = _job(bar)
	verdict("B3 найм за обороной не вытесняет значок обороны", not j4.is_empty()
		and String(j4[1]) == _NI.upg_icon("def", "", bar), String(j4[1]) if not j4.is_empty() else "")
	while not bar.production_queue.is_empty():
		bar.cancel_order_at(0)
	await frames(4)

	print("\n═════ C. Ручка выключена ═════")
	_Opt.bld_work_icon_train = false
	bar.train_from_config("spearman")
	await gsec(0.5)
	verdict("C1 bld_work_icon_train=false — найма над зданием нет", _job(bar).is_empty(), "")
	_Opt.bld_work_icon_train = true
	while not bar.production_queue.is_empty():
		bar.cancel_order_at(0)
	var _u = j1
