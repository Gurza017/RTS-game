extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНДЫ ПАРТИИ — TelemetryLogger (ТЗ 19.09.2026, «Достижение стабильных 60 FPS»)
## ═══════════════════════════════════════════════════════════════════════════
## Лёгкий фоновый модуль: раз в perf_config.telemetry_sec (10 с) снимает
## метрики партии и дописывает их в user://performance_log_<дата>.json.
## Просадка FPS ниже telemetry_spike_fps (30) — мгновенный СРЕЗ: кто на карте
## по родам войск и состояниям, кто просил A* с прошлого среза, состояние
## обоих ИИ, стек тика ядра. Срезы не чаще SPIKE_GAP_SEC.
##
## ЦЕНА: обход реестра бойцов раз в 10 с (4000 бойцов — ~0.3 мс) и запись
## файла целиком (десятки КБ за час). Покадрового пути нет: счётчики
## (nav_routes_built, army_ticks, scan_calls) ведут сами системы, зонд лишь
## берёт разность. В headless FPS движка — частота кадров отрисовки без
## ограничения, срез по нему там не срабатывает; стенды читают last_sample.
##
## ЧТО В СТРОКЕ: t (секунды партии), fps, frame_ms (среднее по окну
## по стенным часам между _process), phys_ms / vis_ms (честные счётчики
## perf_config, если включены), units (живые тикающие), dormant, hidden_slow
## (чужие под пеленой на низкой частоте), corpses, arrows_flying,
## arrows_stuck, nav_per_sec (A* в секунду), nav_blocked_per_sec, scans_per_sec,
## ticks_per_sec (тики бойцов), stuck (MOVING без продвижения), panicking,
## heal_queue (отряды в очереди в замок), squads, gc_kb.

const _Opt := preload("res://scripts/perf_config.gd")
const SPIKE_GAP_SEC := 30.0

var main = null
var last_sample: Dictionary = {}
var samples: Array = []
var spikes: Array = []
var path: String = ""
var _acc: float = 0.0
var _frames: int = 0
var _frame_ms_acc: float = 0.0
var _last_wall_us: int = 0
var _spike_at: float = -1e9
var _prev: Dictionary = {}
var _nav_class_prev: Dictionary = {}
## Прошлые снимки накопителей — разность за образец (ТЗ 19.09.2026, п. 3)
var _tm_prev: Dictionary = {}
var _tm_events_written: int = 0
var enabled: bool = true
var write_file: bool = true

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var d: Dictionary = Time.get_datetime_dict_from_system()
	path = "user://performance_log_%04d-%02d-%02d_%02d%02d.json" % [
		int(d["year"]), int(d["month"]), int(d["day"]), int(d["hour"]), int(d["minute"])]
	_last_wall_us = Time.get_ticks_usec()
	# Честные счётчики физтика и кадра логики — одна пара get_ticks_usec на
	# кадр (perf_config): без них лог партии 19.09 не разделял физику и
	# логику при кадре 25-34 мс
	_Opt.tick_meter = true
	_Opt.vis_meter = true
	_Opt.tick_reset()
	_Opt.vis_reset()
	_prev = _counters()
	# Только настоящая партия: стенды меряют своими окнами, лишние счётчики им шум
	if _Opt.telemetry_deep and write_file:
		_deep_start()

# ═════════════════════════════════════════════════════════════════════════════
# ГЛУБОКАЯ ТЕЛЕМЕТРИЯ (аудит .exe 16.11.2026, ручка telemetry_deep)
# ═════════════════════════════════════════════════════════════════════════════
## Лог партии 16.11: кадр 30 мс = тик армии 11 + картинка 3.3 + 16 мс «где-то
## ещё», и разложить эти 16 мс было нечем; scans_per_sec писал 0.0 (счётчик
## считает только под scan_meter), приказов по источникам в .exe не было вовсе.
## Теперь в каждом образце:
##   sec    — секции кадра стенными часами (как в qa_frame_split): phys (все
##            физшаги кадра), proc (все _process), post (отложенные вызовы,
##            отрисовка, swap), rcpu/rgpu (замер движка), draws;
##   sys    — подсистемы sys_meter, мс на кадр (верхние DEEP_TOP);
##   orders — приказы по «источник|род» в секунду (cmd_meter), orders_per_sec;
##   scans  — сканы сетки по месту вызова в секунду (scan_meter);
##   tgt    — смены цели по родам: [взял, сменил, бросил, качнулся].
## Счётчики perf_config здесь НЕ сбрасываются (их сбрасывают зонды своими
## окнами) — образец берёт разность с прошлым снимком; после чужого сброса
## разность считается от нуля
const DEEP_TOP := 30
var _deep := false
var _dp: Dictionary = {}
var _sec_acc: Dictionary = {}
var _t_phys0: int = 0
var _t_proc0: int = 0
var _t_proc1: int = 0
var _vp_rid: RID

class _Edge extends Node:
	var tl = null
	var last := false
	func _process(_d: float) -> void:
		tl._edge_proc(last)
	func _physics_process(_d: float) -> void:
		if not last:
			tl._edge_phys()
		else:
			tl._edge_phys_end()

func _deep_start() -> void:
	_deep = true
	_Opt.sys_meter = true
	_Opt.cmd_meter = true
	_Opt.scan_meter = true
	var first := _Edge.new()
	first.tl = self
	first.process_priority = -1000000
	first.process_physics_priority = -1000000
	add_child(first)
	var last := _Edge.new()
	last.tl = self
	last.last = true
	last.process_priority = 1000000
	# Метка ПОСЛЕ последнего физузла (ТЗ 20.11.2026): «физика» шла от первого
	# физузла до первого _process и на 4 мс расходилась с gm_physics — теперь
	# делится на «узлы» (physcb) и «после узлов» (сервер физики, удаление узлов,
	# отложенные вызовы, уведомления трансформов)
	last.process_physics_priority = 1000000
	add_child(last)
	_vp_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	# Границы отрисовки — для разбора «вне физики и _process» (ТЗ 19.11.2026)
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_on_post_draw)
	get_tree().root.window_input.connect(_on_window_input)

var _t_pre: int = 0
var _t_post: int = 0
var _t_mark: int = 0
## Под profile_physics: ветки тика, чей ОДИН вызов за кадр занял 4 мс и больше
func _fw_prof_peaks() -> String:
	if not _Opt.profile_physics:
		return ""
	var out: PackedStringArray = PackedStringArray()
	for k in _Opt._prof_max:
		if int(_Opt._prof_max[k]) >= 4000:
			out.append("%s %.1f" % [String(k), float(_Opt._prof_max[k]) * 0.001])
	return (" | ветки-пики: " + ", ".join(out)) if out.size() > 0 else ""
static var fw_stat: Array = [0, 0, 0, 0]
## Зонд defer_probe: мкс отложенных вызовов по подсистеме, после которой они встали в очередь
static var dp_acc: Dictionary = {}
static var dp_last: int = 0
static var dp_frames: int = 0
func _dp_post(bucket: String) -> void:
	_dp_mark.call_deferred(bucket)
static var dp_heavy: Dictionary = {}
static var dp_heavy_n: int = 0
static var dp_heavy_us: int = 0
var _dp_cur: Dictionary = {}
var _dp_t0: int = 0
func _dp_mark(bucket: String) -> void:
	var now: int = Time.get_ticks_usec()
	if dp_last > 0:
		var d: int = now - dp_last
		dp_acc[bucket] = int(dp_acc.get(bucket, 0)) + d
		# Только заметные отрезки: сама метка стоит ~1-2 мкс и у частых подсистем копится
		if d > 50:
			_dp_cur[bucket] = int(_dp_cur.get(bucket, 0)) + d
	dp_last = now
	if bucket == "кадр:конец":
		var tot: int = now - _dp_t0
		if tot > 4000:
			dp_heavy_n += 1
			dp_heavy_us += tot
			for k in _dp_cur:
				dp_heavy[k] = int(dp_heavy.get(k, 0)) + int(_dp_cur[k])
		_dp_cur.clear()
func _fw_mark() -> void:
	_t_mark = Time.get_ticks_usec()
## Партия .exe 01.12.2026: «кадр» 1834 мс на t=2050 — пауза. Узел сторожа на
## паузе не тикает, а отрисовка идёт: кадр, рисовавшийся под паузой, помечается
## здесь, и первый _process после снятия паузы его не считает (в нём физтакт уже
## был, прежний фильтр «дольше 0.6 с без физтакта» его пропускал)
var _fw_was_paused: bool = false
func _on_pre_draw() -> void:
	_t_pre = Time.get_ticks_usec()
	if is_inside_tree() and get_tree().paused:
		_fw_was_paused = true
func _on_post_draw() -> void:
	_t_post = Time.get_ticks_usec()

## ── ВВОД В «МЕЖДУ КАДРАМИ» (партия .exe 27.11.2026) ─────────────────────────
## Обработчики ввода (клик → выделение → панель) исполняются между отрисовкой
## и физтактом: 42 рывка партии по 45-80 мс сидели там без подписи. Сигнал окна
## приходит ДО узлов: от первого события кадра до физтакта — цена обработчиков
var _fw_in_t0: int = 0
var _fw_in_what: String = ""
func _on_window_input(ev: InputEvent) -> void:
	if _fw_in_t0 == 0:
		_fw_in_t0 = Time.get_ticks_usec()
		_fw_in_what = ""
	if ev is InputEventMouseButton:
		_fw_in_what = "мышь %d %s" % [(ev as InputEventMouseButton).button_index, "нажата" if ev.is_pressed() else "отпущена"]
	elif ev is InputEventKey and not ev.is_echo():
		_fw_in_what = "клавиша %s %s" % [OS.get_keycode_string((ev as InputEventKey).keycode), "нажата" if ev.is_pressed() else "отпущена"]

func _edge_phys() -> void:
	if _t_phys0 == 0:
		_t_phys0 = Time.get_ticks_usec()

var _t_phys1: int = 0
func _edge_phys_end() -> void:
	_t_phys1 = Time.get_ticks_usec()
	if _Opt.defer_probe:
		if not _Opt.dp_hook.is_valid():
			_Opt.dp_hook = _dp_post
		dp_last = _t_phys1
		_dp_cur.clear()
		_dp_mark.call_deferred("физ:конец")

func _edge_proc(is_last: bool) -> void:
	var now: int = Time.get_ticks_usec()
	if is_last:
		_t_proc1 = now
		_sec_add("proc", now - _t_proc0)
		_fw_proc_prev = now - _t_proc0
		# Маркер в хвост очереди отложенных вызовов: всё, что отложено за кадр
		# (вход новых узлов в дерево, _ready, расстановка), исполнится до него
		if _Opt.frame_watch:
			_fw_mark.call_deferred()
		if _Opt.defer_probe:
			dp_last = now
			_dp_t0 = now
			dp_frames += 1
			_dp_mark.call_deferred("кадр:конец")
		return
	_t_proc0 = now
	if _t_proc1 > 0:
		if _Opt.frame_watch:
			_fw_check(now)
		_sec_add("phys", (now - _t_phys0) if _t_phys0 > 0 else 0)
		_sec_add("physcb", (_t_phys1 - _t_phys0) if _t_phys0 > 0 and _t_phys1 >= _t_phys0 else 0)
		# _t_proc1 — от прошлого кадра; пауза между кадрами в образец не идёт
		var post: int = (_t_phys0 if _t_phys0 > 0 else now) - _t_proc1
		if post < 500000:
			_sec_add("post", post)
		_sec_add("rcpu", int(1000.0 * (RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid)
			+ RenderingServer.get_frame_setup_time_cpu())))
		_sec_add("rgpu", int(1000.0 * RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)))
		_sec_add("draws", int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		_sec_add("n", 1)
	_t_phys0 = 0

# ── СТОРОЖ ТЯЖЁЛЫХ КАДРОВ (ТЗ 19.11.2026, ручка frame_watch) ────────────────
# Кадр = от начала прошлого _process до начала этого: прошлые _process и
# отрисовка + физтакты этого прохода. Длиннее frame_watch_ms — строка в лог и
# событие heavy_frame: секции, число физтактов, этапы (perf_config._fw),
# приказы / сканы / A* за кадр. Копилка этапов чистится здесь же, каждый кадр
var _fw_t0: int = 0
var _fw_proc_prev: int = 0
var _fw_last_us: int = -100000000
var _fw_skipped: int = 0
var _fw_cmd: int = 0
var _fw_scan: int = 0
var _fw_nav: int = 0
var _fw_gc1: int = 0
var _fw_gc2: int = 0
var _fw_gc0: int = 0
var _fw_nodes: int = 0
var _fw_objs: int = 0
var _fw_tex: int = 0
var _fw_buf: int = 0
var heavy_frames: int = 0
var heavy_worst_ms: float = 0.0

func _fw_check(now: int) -> void:
	var total: int = now - _fw_t0 if _fw_t0 > 0 else 0
	_fw_t0 = now
	var proc_us: int = _fw_proc_prev
	_fw_proc_prev = 0
	var cmd: int = _Opt.cmd_total - _fw_cmd
	var scan: int = _Opt.scan_calls - _fw_scan
	var nav: int = _Opt.nav_calls - _fw_nav
	_fw_cmd = _Opt.cmd_total
	_fw_scan = _Opt.scan_calls
	_fw_nav = _Opt.nav_calls
	var ticks: int = _Opt.fw_phys_ticks
	_Opt.fw_phys_ticks = 0
	# Сборки мусора .NET за кадр (поколения 1 и 2 — блокирующие)
	var gc1: int = 0
	var gc2: int = 0
	if GameManager.army != null:
		var c1: int = GameManager.army.gc_count(1)
		var c2: int = GameManager.army.gc_count(2)
		gc1 = c1 - _fw_gc1
		gc2 = c2 - _fw_gc2
		_fw_gc1 = c1
		_fw_gc2 = c2
	# ── ЧТО ЛЕЖИТ ВНЕ ФИЗИКИ И _process (ТЗ 19.11.2026, второе письмо) ────────
	# хвост — от конца последнего _process до начала отрисовки: таймеры, твины,
	# отложенные вызовы, удаление узлов (queue_free); отрисовка — frame_pre_draw …
	# frame_post_draw (обновление буферов/текстур, шейдеры, вывод кадра); между —
	# от конца отрисовки до первого физтакта/_process: звук, ввод, события окна.
	# Рядом — что изменилось за кадр: узлы, объекты, память текстур и буферов
	var tail_us: int = maxi(_t_pre - _t_proc1, 0) if _t_pre >= _t_proc1 else 0
	var defer_us: int = clampi(_t_mark - _t_proc1, 0, tail_us)
	var draw_us: int = maxi(_t_post - _t_pre, 0)
	# Копилка зондам: кадров, сумма хвоста, кадров с хвостом > 5 мс, сумма отрисовки
	fw_stat[0] += 1
	fw_stat[1] += tail_us
	fw_stat[2] += 1 if tail_us > 5000 else 0
	fw_stat[3] += draw_us
	var gap_us: int = maxi((_t_phys0 if _t_phys0 > 0 else now) - _t_post, 0) if _t_post >= _t_pre else 0
	var in_us: int = clampi((_t_phys0 if _t_phys0 > 0 else now) - _fw_in_t0, 0, gap_us) if _fw_in_t0 >= _t_post and _fw_in_t0 > 0 else 0
	var in_what: String = _fw_in_what
	_fw_in_t0 = 0
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var objs: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var tex_kb: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1024)
	var buf_kb: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1024)
	var d_nodes: int = nodes - _fw_nodes
	var d_objs: int = objs - _fw_objs
	var d_tex: int = tex_kb - _fw_tex
	var d_buf: int = buf_kb - _fw_buf
	_fw_nodes = nodes
	_fw_objs = objs
	_fw_tex = tex_kb
	_fw_buf = buf_kb
	var gc0: int = 0
	if GameManager.army != null:
		var c0: int = GameManager.army.gc_count(0)
		gc0 = c0 - _fw_gc0
		_fw_gc0 = c0
	# Пауза, сворачивание окна, загрузка — не кадр партии
	# Кадр длиннее 0.6 с без единого физтакта — снятая пауза/свёрнутое окно
	# (партия 27.11.2026: 7 ложных «кадров» по 0.7-5 с с «тактов 0»)
	var was_paused: bool = _fw_was_paused
	_fw_was_paused = false
	if total <= int(_Opt.frame_watch_ms * 1000.0) or total > 5000000 or get_tree().paused or was_paused or _frames < 30 \
			or (total > 600000 and _t_phys0 <= 0):
		_Opt._fw.clear(); _Opt.fw_unit_us = 0; _Opt._prof_max.clear(); _Opt.fw_art.clear()
		return
	heavy_frames += 1
	var ms: float = float(total) * 0.001
	heavy_worst_ms = maxf(heavy_worst_ms, ms)
	# Кадр в 1.3 порога и длиннее пишется всегда: лимит строк глотал именно редкие пики
	if ms < _Opt.frame_watch_ms * 1.3 and now - _fw_last_us < int(_Opt.frame_watch_gap_sec * 1000000.0):
		_fw_skipped += 1
		_Opt._fw.clear(); _Opt.fw_unit_us = 0; _Opt._prof_max.clear(); _Opt.fw_art.clear()
		return
	_fw_last_us = now
	var phys_us: int = (now - _t_phys0) if _t_phys0 > 0 else 0
	var physcb_us: int = (_t_phys1 - _t_phys0) if _t_phys0 > 0 and _t_phys1 >= _t_phys0 else phys_us
	# Неучтённый _process: секция минус сумма этапов верхнего уровня, считанных
	# в _process (этапы физики и вложенные в другие этапы в сумму не идут)
	var proc_known: int = 0
	for k in _Opt._fw:
		var ks: String = String(k)
		if ks.begins_with("тик:") or ks.begins_with("t_") or ks == "gm_physics" or ks == "squad_cmd" or ks.begins_with("картинка:"):
			continue
		if _FW_NESTED.has(ks):
			continue
		proc_known += int(_Opt._fw[k])
	var proc_other: int = maxi(proc_us - proc_known, 0)
	var rows: Array = []
	for k in _Opt._fw:
		# gm_physics / gm_process — обёртки: их состав идёт своими строками
		if int(_Opt._fw[k]) >= 300:
			rows.append([k, int(_Opt._fw[k])])
	rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	var parts: PackedStringArray = PackedStringArray()
	var top: Dictionary = {}
	for i in range(mini(16 if proc_other > 10000 else 10, rows.size())):
		parts.append("%s %.1f" % [String(rows[i][0]), float(rows[i][1]) * 0.001])
		top[String(rows[i][0])] = snappedf(float(rows[i][1]) * 0.001, 0.1)
	var units: int = GameManager.active_units() if GameManager.has_method("active_units") else 0
	var rcpu: float = RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid) + RenderingServer.get_frame_setup_time_cpu()
	var rgpu: float = RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)
	print("[ТЯЖЁЛЫЙ КАДР] t=%.0f кадр %.0f мс: физика %.1f (тактов %d; узлы %.1f, после узлов %.1f), _process %.1f (вне этапов %.1f), вне них %.1f [хвост кадра %.1f (из них отложенные вызовы %.1f), отрисовка %.1f, между кадрами %.1f%s; рендер CPU %.1f, GPU %.1f; узлов %+d, объектов %+d, текстуры %+d КБ, буферы %+d КБ, GC0 %d] | %s | приказов %d, сканов %d, A* %d | бойцов в тике %d%s" % [
		_clock(), ms, float(phys_us) * 0.001, ticks, float(physcb_us) * 0.001, float(phys_us - physcb_us) * 0.001, float(proc_us) * 0.001, float(proc_other) * 0.001,
		maxf(ms - float(phys_us + proc_us) * 0.001, 0.0), float(tail_us) * 0.001, float(defer_us) * 0.001, float(draw_us) * 0.001, float(gap_us) * 0.001,
		(" (из них ввод %.1f: %s)" % [float(in_us) * 0.001, in_what if in_what != "" else "движение мыши"]) if in_us >= 1000 else "",
		rcpu, rgpu, d_nodes, d_objs, d_tex, d_buf, gc0, ", ".join(parts), cmd, scan, nav, units,
		((" | сборка мусора .NET: gen1 %d, gen2 %d" % [gc1, gc2]) if gc1 + gc2 > 0 else "")
		+ _fw_prof_peaks()
		+ ((" | листы с диска: " + "; ".join(_Opt.fw_art)) if not _Opt.fw_art.is_empty() else "")
		+ ((" | самый долгий тик бойца %.1f мс: %s" % [float(_Opt.fw_unit_us) * 0.001, _Opt.fw_unit_desc]) if _Opt.fw_unit_us >= 2000 else "")
		+ ((" | пропущено строк: %d" % _fw_skipped) if _fw_skipped > 0 else "")])
	GameManager.tm_event("heavy_frame", {"ms": snappedf(ms, 0.1), "phys": snappedf(float(phys_us) * 0.001, 0.1),
		"ticks": ticks, "proc": snappedf(float(proc_us) * 0.001, 0.1), "top": top, "cmd": cmd, "scan": scan,
		"nav": nav, "units": units, "skipped": _fw_skipped, "gc1": gc1, "gc2": gc2,
		"tail": snappedf(float(tail_us) * 0.001, 0.1), "draw": snappedf(float(draw_us) * 0.001, 0.1), "gap": snappedf(float(gap_us) * 0.001, 0.1), "input": snappedf(float(in_us) * 0.001, 0.1), "input_what": in_what,
		"d_nodes": d_nodes, "d_objs": d_objs, "d_tex_kb": d_tex, "d_buf_kb": d_buf})
	_fw_skipped = 0
	_Opt._fw.clear(); _Opt.fw_unit_us = 0; _Opt._prof_max.clear(); _Opt.fw_art.clear()

## Этапы, вложенные в другие этапы _process (в сумму «учтено» дважды не идут)
const _FW_NESTED := {"gg_scan": 1, "gg_wake": 1, "gg_idle": 1, "gg_order": 1, "go_production": 1, "go_prune": 1, "go_waves": 1, "go_guards": 1, "ld_sorties": 1,
	"ai_command_squads_defensive": 1, "ai_apply": 1, "ai_fit": 1, "ai_drain": 1, "ai_tac_tick": 1, "ai_tactical": 1,
	"ai_tick_reinforcement": 1, "ai_command_retaliation": 1, "ai_t_kite": 1, "cm_route": 1, "cm_land": 1, "br_nav": 1,
	"cm_p2": 1, "cm_p3": 1, "cm_p4": 1, "cm_t1": 1, "cm_tail": 1, "autosave_capture": 1, "fog_core": 1, "fog_wake": 1}

func _sec_add(k: String, v: int) -> void:
	var c: Variant = _sec_acc.get(k)
	_sec_acc[k] = v if c == null else int(c) + v

## Разность накопителя «ключ → число» с прошлым снимком; верхние top по убыванию,
## значение × scale, округление до step
func _deep_delta(tag: String, cur: Dictionary, scale: float, step: float, top: int) -> Dictionary:
	var pv: Variant = _dp.get(tag)
	var prev: Dictionary = pv if pv != null else {}
	var rows: Array = []
	for k in cur:
		var c: int = int(cur[k])
		var p: Variant = prev.get(k)
		var d: int = c - (int(p) if p != null and int(p) <= c else 0)
		if d > 0:
			rows.append([k, d])
	_dp[tag] = cur.duplicate()
	rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	var out: Dictionary = {}
	for i in range(mini(top, rows.size())):
		out[String(rows[i][0])] = snappedf(float(rows[i][1]) * scale, step)
	return out

func _deep_fill(row: Dictionary, wall: float) -> void:
	var nf: float = maxf(float(int(_sec_acc.get("n", 0))), 1.0)
	var sec: Dictionary = {}
	for k in ["phys", "physcb", "proc", "post", "rcpu", "rgpu"]:
		sec[k] = snappedf(float(int(_sec_acc.get(k, 0))) / 1000.0 / nf, 0.01)
	sec["draws"] = int(float(int(_sec_acc.get("draws", 0))) / nf)
	row["sec"] = sec
	_sec_acc.clear()
	row["sys"] = _deep_delta("sys", _Opt._sys_usec, 0.001 / nf, 0.01, DEEP_TOP)
	# Приказы: ключ копилки «источник|род|состояние» → «источник|род»
	var by: Dictionary = {}
	for k in _Opt._cmd_counts:
		var s: String = k
		var cut: int = s.rfind("|")
		var kk: String = s.substr(0, cut) if cut > 0 else s
		var c: Variant = by.get(kk)
		by[kk] = int(_Opt._cmd_counts[k]) if c == null else int(c) + int(_Opt._cmd_counts[k])
	row["orders"] = _deep_delta("cmd", by, 1.0 / wall, 0.1, DEEP_TOP)
	var ct: int = _Opt.cmd_total
	var cp: int = int(_dp.get("cmd_total", 0))
	row["orders_per_sec"] = snappedf(float(ct - (cp if cp <= ct else 0)) / wall, 0.1)
	_dp["cmd_total"] = ct
	row["scans"] = _deep_delta("scan", _Opt.scan_sites, 1.0 / wall, 0.1, 12)
	# Смены цели по родам: [взял, сменил, бросил, качнулся] за образец
	var tg: Dictionary = {}
	var tpv: Variant = _dp.get("tgt")
	var tprev: Dictionary = tpv if tpv != null else {}
	var tcur: Dictionary = {}
	for cls in Unit.tgt_by_class:
		var a: PackedInt32Array = Unit.tgt_by_class[cls]
		tcur[cls] = a.duplicate()
		var pv2: Variant = tprev.get(cls)
		var pa: PackedInt32Array = pv2 if pv2 != null else PackedInt32Array([0, 0, 0, 0])
		var d: Array = [0, 0, 0, 0]
		var any := false
		for i in range(mini(4, a.size())):
			var p0: int = pa[i] if pa[i] <= a[i] else 0
			d[i] = a[i] - p0
			if d[i] > 0:
				any = true
		if any:
			tg[String(cls)] = d
	_dp["tgt"] = tcur
	row["tgt"] = tg

func _counters() -> Dictionary:
	return {
		"nav": GameManager.nav_routes_built,
		"nav_blk": GameManager.nav_blocked_calls,
		"scan": _Opt.scan_calls,
		"ticks": GameManager.army_ticks,
		"unit_ticks": GameManager.army.tick_listed() if GameManager.army != null and GameManager.army.has_method("tick_listed") else 0,
		"wall_us": Time.get_ticks_usec(),
	}

## Пауза — не кадр: без сброса первый кадр после паузы получал все её секунды
## (лог 22.10.2026: «кадр 363 / 654 мс» при FPS 60 — это паузы игрока)
func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED:
		_last_wall_us = Time.get_ticks_usec()

func _process(delta: float) -> void:
	if not enabled:
		return
	var now_us: int = Time.get_ticks_usec()
	_frame_ms_acc += float(now_us - _last_wall_us) * 0.001
	if _Opt.fps_probe:
		if _fp_n < _fp.size():
			_fp[_fp_n] = float(now_us - _last_wall_us) * 0.001
			_fp_n += 1
	_last_wall_us = now_us
	_frames += 1
	_acc += delta
	var fps: float = Engine.get_frames_per_second()
	if fps < _Opt.telemetry_spike_fps and _clock() - _spike_at >= SPIKE_GAP_SEC and _frames > 30:
		_spike_at = _clock()
		spikes.append(_snapshot(fps))
		_flush()
	if _acc >= _Opt.telemetry_sec:
		var _ts: int = Time.get_ticks_usec()
		_sample()
		if _deep:
			_Opt.sys_add("telemetry", Time.get_ticks_usec() - _ts)

## ── ЗОНД FPS (ручка fps_probe) ──────────────────────────────────────────────
## Длительности кадров окна — в заранее выделенный массив (без аллокаций в
## кадре); раз в fps_probe_sec — перцентили и одна строка в лог партии
const FP_CAP := 16384
var _fp := PackedFloat32Array()
var _fp_n: int = 0
var _fp_since: float = 0.0
var _fp_phys: float = 0.0
var _fp_vis: float = 0.0
var _fp_rows: int = 0
var _fp_cmd: int = 0
var _fp_heavy: int = 0
var fp_last: Dictionary = {}      # стендам и зондам
var fp_lines: int = 0

func _fp_line(row: Dictionary) -> void:
	if _fp.size() != FP_CAP:
		_fp.resize(FP_CAP)
		_fp_n = 0
		_fp_cmd = _Opt.cmd_total
		_fp_heavy = heavy_frames
		return
	_fp_since += _acc
	_fp_phys += maxf(float(row.get("phys_ms", 0.0)), 0.0)
	_fp_vis += maxf(float(row.get("vis_ms", 0.0)), 0.0)
	_fp_rows += 1
	if _fp_since < _Opt.fps_probe_sec or _fp_n < 8:
		return
	var a: PackedFloat32Array = _fp.slice(0, _fp_n)
	a.sort()
	var total: float = 0.0
	for v in a:
		total += v
	var p50: float = a[_fp_n / 2]
	var p99: float = a[mini(int(float(_fp_n) * 0.99), _fp_n - 1)]
	var worst: float = a[_fp_n - 1]
	# «1 % худших»: средний FPS по самой медленной сотой доле кадров
	var k: int = maxi(_fp_n / 100, 1)
	var slow: float = 0.0
	for i in range(_fp_n - k, _fp_n):
		slow += a[i]
	var fps_avg: float = 1000.0 * float(_fp_n) / maxf(total, 0.001)
	var fps_low: float = 1000.0 * float(k) / maxf(slow, 0.001)
	fp_last = {"t": row.get("t", 0.0), "fps": snappedf(fps_avg, 0.1), "low1": snappedf(fps_low, 0.1), "p50": snappedf(p50, 0.1),
		"p99": snappedf(p99, 0.1), "worst": snappedf(worst, 0.1), "phys": snappedf(_fp_phys / float(_fp_rows), 0.01),
		"vis": snappedf(_fp_vis / float(_fp_rows), 0.01), "units": row.get("units", 0), "moving": row.get("moving", 0),
		"attacking": row.get("attacking", 0), "arrows": row.get("arrows_flying", 0),
		"orders": _Opt.cmd_total - _fp_cmd, "heavy": heavy_frames - _fp_heavy}
	fp_lines += 1
	print("[FPS] t=%.0f за %.0f с: FPS %.0f (1%% худших %.0f), кадр p50 %.1f / p99 %.1f / худший %.0f мс; физтик %.2f мс, логика кадра %.2f мс; живых %d (идут %d, бьются %d), стрел %d, тел %d; приказов %d, тяжёлых кадров %d" % [
		float(fp_last["t"]), _fp_since, fps_avg, fps_low, p50, p99, worst, float(fp_last["phys"]), float(fp_last["vis"]),
		int(fp_last["units"]), int(fp_last["moving"]), int(fp_last["attacking"]), int(fp_last["arrows"]), int(row.get("corpses", 0)),
		int(fp_last["orders"]), int(fp_last["heavy"])])
	GameManager.tm_event("fps_probe", fp_last)
	_fp_n = 0
	_fp_since = 0.0
	_fp_phys = 0.0
	_fp_vis = 0.0
	_fp_rows = 0
	_fp_cmd = _Opt.cmd_total
	_fp_heavy = heavy_frames

func _clock() -> float:
	if main != null and is_instance_valid(main):
		return float(main.get("_match_clock"))
	return float(Time.get_ticks_msec()) * 0.001

## Юнит «застрял»: хочет идти (MOVING, цель дальше допуска), а не движется
static func unit_stuck(u: Unit) -> bool:
	if u.state != Unit.State.MOVING or not u.tick_on:
		return false
	var p: Vector3 = u.global_position
	var t: Vector3 = u.move_target
	if Vector2(t.x - p.x, t.z - p.z).length() < 2.0:
		return false
	return not u.moved_recently()

func _sample() -> void:
	var cur: Dictionary = _counters()
	var wall: float = maxf(float(int(cur["wall_us"]) - int(_prev["wall_us"])) * 1e-6, 0.001)
	var units := 0
	var stuck := 0
	var panicking := 0
	var moving := 0
	var attacking := 0
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un == null or un.is_dead():
			continue
		units += 1
		if un.state == Unit.State.MOVING:
			moving += 1
			if unit_stuck(un):
				stuck += 1
		elif un.state == Unit.State.ATTACKING:
			attacking += 1
		if un.is_panicked():
			panicking += 1
	var hq := 0
	for sid in GameManager.squads:
		if bool((GameManager.squads[sid] as Dictionary).get("heal_queue", false)):
			hq += 1
	var row: Dictionary = {
		"t": snappedf(_clock(), 0.1),
		"fps": snappedf(Engine.get_frames_per_second(), 0.1),
		"frame_ms": snappedf(_frame_ms_acc / maxf(float(_frames), 1.0), 0.01),
		"phys_ms": snappedf(_Opt.tick_ms(), 0.01) if _Opt.tick_meter else -1.0,
		"vis_ms": snappedf(_Opt.vis_ms(), 0.01) if _Opt.vis_meter else -1.0,
		"units": units,
		"moving": moving,
		"attacking": attacking,
		"dormant": GameManager.dormant_units,
		"hidden_slow": GameManager.army.tick_hidden() if GameManager.army != null else 0,
		"corpses": GameManager.corpses.count() if GameManager.corpses != null else 0,
		"arrows_flying": GameManager.army.arrow_flights() if GameManager.army != null and GameManager.army.has_method("arrow_flights") else 0,
		"arrows_stuck": GameManager.stuck_arrow_count(),
		"nav_per_sec": snappedf(float(int(cur["nav"]) - int(_prev["nav"])) / wall, 0.1),
		"nav_blocked_per_sec": snappedf(float(int(cur["nav_blk"]) - int(_prev["nav_blk"])) / wall, 0.1),
		"scans_per_sec": snappedf(float(int(cur["scan"]) - int(_prev["scan"])) / wall, 0.1),
		"ticks_per_sec": snappedf(float(int(cur["ticks"]) - int(_prev["ticks"])) / wall, 0.1),
		"stuck": stuck,
		# Накопленные: поиск проходимой точки не нашёл ничего (аудит 22.10,
		# событие passable_miss — сводка раз в 5 с) и выносы из стволов
		"passable_miss": GameManager.passable_misses,
		"trap_pushes": GameManager.trap_pushes,
		"panicking": panicking,
		"heal_queue": hq,
		"squads": GameManager.squads.size(),
		"reserve": _sleeper_state(GameManager.main.get("goblin_reserve") if GameManager.main != null else null),
		"guard": _sleeper_state(GameManager.main.get("enemy_guard") if GameManager.main != null else null),
		"gc_kb": snappedf(float(GameManager.army.gc_allocated()) / 1024.0, 0.1) if GameManager.army != null and GameManager.army.has_method("gc_allocated") else -1.0,
		# ── ТЗ 19.09.2026, п. 3: ИИ, экономика, урон, способности ─────────
		"ai": _ai_state(),
		"economy": _economy(),
		"damage_in": _delta_nested(GameManager.tm_damage_in, "dmg_in"),
		"damage_out": _delta_nested(GameManager.tm_damage_out, "dmg_out"),
		"abilities": _delta_flat(GameManager.tm_abilities, "abil"),
	}
	if _deep:
		_deep_fill(row, wall)
	if _Opt.tick_meter:
		_Opt.tick_reset()
	if _Opt.vis_meter:
		_Opt.vis_reset()
	if _Opt.fps_probe:
		_fp_line(row)
	last_sample = row
	samples.append(row)
	_prev = cur
	_acc = 0.0
	_frames = 0
	_frame_ms_acc = 0.0
	_flush()

## Состояние обоих ИИ — в каждом образце, а не только в срезе (аудит
## партий 19.09.2026: фазы орды между срезами не видны, goblin_squads = −1)
func _ai_state() -> Dictionary:
	var ai: Dictionary = {}
	if main == null or not is_instance_valid(main):
		return ai
	var gai = main.get("goblin_ai")
	if gai != null and is_instance_valid(gai):
		ai["goblin_phase"] = String(gai.get("phase"))
		var gs = gai.get("squads")
		ai["goblin_squads"] = (gs as Array).size() if gs is Array else ((gs as Dictionary).size() if gs is Dictionary else -1)
		if gai.has_method("assault_gate"):
			ai["goblin_gate"] = gai.call("assault_gate")
		ai["goblin_clock"] = snappedf(float(gai.get("clock")), 1.0)
		# Развитие орды (ТЗ 03.12.2026, ручка goblin_forge_ages): кузница, ранги волн, золото
		if _Opt.goblin_forge_ages:
			var gf = gai.get("_gforge")
			if gf != null and gf.has_method("summary"):
				ai["horde_forge"] = gf.call("summary")
			ai["horde_wave_ranked"] = int(gai.get("wave_ranked"))
			ai["horde_gold"] = snappedf(ResourceManager.get_amount(Constants.FACTION_GOBLIN, Constants.RESOURCE_GOLD), 1.0)
	var eai = main.get("enemy_ai")
	if eai != null and is_instance_valid(eai):
		ai["red_retaliation"] = bool(eai.call("retaliation_active")) if eai.has_method("retaliation_active") else false
		var rs = eai.get("squads")
		ai["red_squads"] = (rs as Array).size() if rs is Array else -1
		ai["red_clock"] = snappedf(float(eai.get("clock")), 1.0)
		ai["red_retaliations"] = int(eai.get("retaliations"))
		ai["red_retaliation_refusals"] = int(eai.get("retaliation_refusals"))
		# ТЗ 29.09.2026, п. 1: почему нет армии — видно по еде и найму
		var field := 0
		if rs is Array:
			for s in rs:
				if String((s as Dictionary).get("role", "")) != "retreat":
					field += 1
		ai["red_field"] = field
		ai["red_food"] = snappedf(ResourceManager.get_amount(Constants.FACTION_ENEMY, Constants.RESOURCE_FOOD), 1.0)
		ai["red_wood"] = snappedf(ResourceManager.get_amount(Constants.FACTION_ENEMY, Constants.RESOURCE_WOOD), 1.0)
		ai["red_gold"] = snappedf(ResourceManager.get_amount(Constants.FACTION_ENEMY, Constants.RESOURCE_GOLD), 1.0)
		ai["red_last_action"] = String(eai.get("last_action"))
		ai["red_lent"] = int(eai.get("retaliation_lent"))
	return ai

## Склад, приток и расход за образец — игрок, красный ИИ, орда
func _economy() -> Dictionary:
	var out: Dictionary = {}
	for fac in [Constants.FACTION_PLAYER, Constants.FACTION_ENEMY, Constants.FACTION_GOBLIN]:
		var stock: Dictionary = {}
		var per: Variant = ResourceManager.resources.get(fac)
		if per != null:
			for t in (per as Dictionary):
				stock[str(t)] = snappedf(float((per as Dictionary)[t]), 0.1)
		out[str(fac)] = {
			"stock": stock,
			"income": _delta_res(ResourceManager.tm_income, fac, "inc"),
			"spent": _delta_res(ResourceManager.tm_spent, fac, "spent"),
		}
	return out

func _delta_res(src: Dictionary, fac: int, tag: String) -> Dictionary:
	var out: Dictionary = {}
	var per: Variant = src.get(fac)
	if per == null:
		return out
	var key: String = "%s:%d" % [tag, fac]
	var prev: Dictionary = _tm_prev.get(key, {})
	var cur: Dictionary = (per as Dictionary).duplicate()
	for t in cur:
		var d: float = float(cur[t]) - float(prev.get(t, 0.0))
		if d > 0.001:
			out[str(t)] = snappedf(d, 0.1)
	_tm_prev[key] = cur
	return out

## Разность вложенного накопителя (сторона → род → число) за образец
func _delta_nested(src: Dictionary, tag: String) -> Dictionary:
	var out: Dictionary = {}
	for fac in src:
		var per: Dictionary = src[fac]
		var key: String = "%s:%s" % [tag, str(fac)]
		var prev: Dictionary = _tm_prev.get(key, {})
		var cur: Dictionary = per.duplicate()
		var row: Dictionary = {}
		for k in cur:
			var d: float = float(cur[k]) - float(prev.get(k, 0.0))
			if d > 0.001:
				row[String(k)] = snappedf(d, 0.1)
		_tm_prev[key] = cur
		if not row.is_empty():
			out[str(fac)] = row
	return out

## Разность плоского накопителя за образец
func _delta_flat(src: Dictionary, tag: String) -> Dictionary:
	var out: Dictionary = {}
	var prev: Dictionary = _tm_prev.get(tag, {})
	var cur: Dictionary = src.duplicate()
	for k in cur:
		var d: int = int(cur[k]) - int(prev.get(k, 0))
		if d > 0:
			out[String(k)] = d
	_tm_prev[tag] = cur
	return out

## Резерв орды / охрана крепости: сколько отрядов спит, тревога, взаймы
func _sleeper_state(node) -> Dictionary:
	if node == null or not is_instance_valid(node) or not node.has_method("asleep_count"):
		return {}
	var out: Dictionary = {
		"squads": (node.get("squads") as Array).size(),
		"asleep": int(node.call("asleep_count")),
		"alarm": bool(node.get("alarm")),
	}
	var lent = node.get("lent")
	if lent != null:
		out["lent"] = (lent as Dictionary).size()
	return out

## Срез на просадке: кто на карте, кто просит A*, что делают ИИ
func _snapshot(fps: float) -> Dictionary:
	var by_class: Dictionary = {}
	for u in GameManager._live_units:
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un == null or un.is_dead():
			continue
		var k: String = String(un.stat_id)
		var e: Dictionary = by_class.get(k, {"n": 0, "moving": 0, "attacking": 0, "stuck": 0, "panic": 0, "ticking": 0})
		e["n"] = int(e["n"]) + 1
		if un.tick_on:
			e["ticking"] = int(e["ticking"]) + 1
		if un.state == Unit.State.MOVING:
			e["moving"] = int(e["moving"]) + 1
			if unit_stuck(un):
				e["stuck"] = int(e["stuck"]) + 1
		elif un.state == Unit.State.ATTACKING:
			e["attacking"] = int(e["attacking"]) + 1
		if un.is_panicked():
			e["panic"] = int(e["panic"]) + 1
		by_class[k] = e
	var nav_delta: Dictionary = {}
	for k in GameManager.nav_req_class:
		var d: int = int(GameManager.nav_req_class[k]) - int(_nav_class_prev.get(k, 0))
		if d > 0:
			nav_delta[k] = d
	_nav_class_prev = GameManager.nav_req_class.duplicate()
	var ai: Dictionary = {}
	if main != null and is_instance_valid(main):
		ai = _ai_state()
	return {
		"t": snappedf(_clock(), 0.1),
		"fps": snappedf(fps, 0.1),
		"by_class": by_class,
		"nav_requests_since_last": nav_delta,
		"ai": ai,
		"core": {
			"tick_listed": GameManager.army.tick_listed() if GameManager.army.has_method("tick_listed") else -1,
			"tick_skipped": GameManager.army.tick_skipped() if GameManager.army.has_method("tick_skipped") else -1,
			"hidden_slow": GameManager.army.tick_hidden(),
		},
		"nav_worst_usec": GameManager.nav_worst_usec,
	}

var _js_samples := PackedStringArray()
var _js_spikes := PackedStringArray()
var _js_events := PackedStringArray()
var _js_ev_head: Variant = null

func _flush() -> void:
	if not write_file:
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	var _t0: int = Time.get_ticks_usec()
	if _Opt.telemetry_inc_flush:
		# ── ДОБАВОЧНАЯ СЕРИАЛИЗАЦИЯ (ТЗ 19.11.2026) ─────────────────────────
		# Весь журнал партии (к 90-й минуте 2.4 МБ) заново превращался в JSON
		# раз в 10 с и на КАЖДОМ провале FPS — рывок 50-120 мс, который сам
		# же и ронял FPS под порог. Теперь в строки превращаются только новые
		# записи; готовые куски лежат строками и склеиваются
		for i in range(_js_samples.size(), samples.size()):
			_js_samples.append(JSON.stringify(samples[i], "", false))
		for i in range(_js_spikes.size(), spikes.size()):
			_js_spikes.append(JSON.stringify(spikes[i], "", false))
		var ev: Array = GameManager.tm_events
		# Журнал событий подрезают с головы — тогда кэш строк собирается заново
		if ev.size() < _js_events.size() or (not ev.is_empty() and not is_same(ev[0], _js_ev_head)):
			_js_events.clear()
		for i in range(_js_events.size(), ev.size()):
			_js_events.append(JSON.stringify(ev[i], "", false))
		_js_ev_head = ev[0] if not ev.is_empty() else null
		f.store_string('{"samples":[')
		f.store_string(",".join(_js_samples))
		f.store_string('],"spikes":[')
		f.store_string(",".join(_js_spikes))
		f.store_string('],"events":[')
		f.store_string(",".join(_js_events))
		f.store_string(']}')
	else:
		f.store_string(JSON.stringify({"samples": samples, "spikes": spikes,
			"events": GameManager.tm_events}, "", false))
	f.close()
	if _Opt.sys_meter: _Opt.sys_add("telemetry_flush", Time.get_ticks_usec() - _t0)

func spike_count() -> int:
	return spikes.size()
