extends "res://qa_lib/Base.gd"
## МАТРИЦА 21.12.2026, правка 2: ПОКА ИДЁТ РАЗДАЧА ПРИКАЗА, HUD НЕ ПЕРЕСЧИТЫВАЕТ
## ПАНЕЛЬ ВЫДЕЛЕНИЯ (живые цифры, подсветка кнопок режима) — один раз по
## завершении. Замер на сейвах: hud в тяжёлых кадрах раздачи 5.0-5.7 → 3.2-3.7 мс.
## Сцена: 14 отрядов копейщиков игрока (420 бойцов — больше order_batch_min_men),
## выделение всей армии, приказ [A] настоящим путём (order_at_world) — очередь
## раздачи живёт несколько кадров.
##   A — очередь раздачи действительно растянута на кадры (сцена честная);
##   B — пока очередь не пуста, взведённый признак «цифры устарели» не снимается;
##   C — после опустевшей очереди цифры пересчитаны (признак снят) не позже 0.5 с;
##   D — без приказа панель освежается как раньше.
## A/B: knob=hud_defer_while_orders:0 — B не ставится (пересчёт идёт в раздаче).
## godot --headless --path . res://qa_m20_02_hud_defer/Test.tscn -- nowait=1
const SP := 0.58

func _init() -> void:
	STAND = "qa_m20_02_hud_defer"

func _cases() -> void:
	GameManager.truce_override = 0
	var origin: Vector3 = flat_spot(90.0, 60.0) + Vector3(20, 0, 10)
	main._clear_area_of_resources(origin, 70.0)
	var men: Array = []
	for k in range(14):
		var sid: int = _squad("spearman", P, origin + Vector3(float(k % 7) * 7.0, 0, float(k / 7) * 6.0), 30, 10)
		men.append_array(_members(sid))
	await frames(6)
	_select(men)
	await frames(4)
	var hud: HUD = main.hud
	var sm = main.selection_manager
	var on: bool = _Opt.hud_defer_while_orders
	# D — без приказа: взведённый признак снимается обычным порядком
	hud._counts_dirty = true
	hud._counts_ms = 0
	await frames(3)
	verdict("D без раздачи панель освежается как раньше", not hud._counts_dirty)
	# Приказ [A] всей армией — очередь раздачи на несколько кадров
	var skips0: int = HUD.hud_defer_skips
	sm.order_at_world(origin + Vector3(60.0, 0, 3.0), true)
	var q_frames := 0
	var kept := 0
	var guard := 0
	while sm.orders_pending() and guard < 2000:
		guard += 1
		hud._counts_dirty = true
		hud._counts_ms = 0          # срок «не чаще 4 раз в секунду» не мешает замеру
		await frames(1)
		if sm.orders_pending():
			q_frames += 1
			if hud._counts_dirty:
				kept += 1
	verdict("A очередь раздачи растянута на кадры (сцена честная)", q_frames >= 3, "кадров с очередью %d" % q_frames)
	if on:
		verdict("B пока идёт раздача, панель не пересчитывается", kept == q_frames and HUD.hud_defer_skips - skips0 >= q_frames,
			"признак цел в %d из %d кадров, пропусков HUD %d" % [kept, q_frames, HUD.hud_defer_skips - skips0])
	else:
		print("  B (ручка выкл.): признак цел в %d из %d кадров раздачи, пропусков HUD %d" % [kept, q_frames, HUD.hud_defer_skips - skips0])
	# C — после раздачи: один пересчёт, признак снят
	hud._counts_dirty = true
	hud._counts_ms = 0
	var waited := 0
	while hud._counts_dirty and waited < 30:
		waited += 1
		await frames(1)
	verdict("C после раздачи цифры панели пересчитаны", not hud._counts_dirty, "через %d кадров" % waited)
