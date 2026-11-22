extends Node
## ═════════════════════════════════════════════════════════════════════════════
## ЧАСЫ КАДРА ДЛЯ МАССОВЫХ ЗОНДОВ (ТЗ 19.11.2026): процессорная цена кадра без
## отрисовки (headless её не имеет). Два узла с крайними process_priority
## стоят первым и последним в _physics_process и _process всего дерева:
## разность их меток — цена физкадра (вся армия, ИИ, ядро) и кадра отрисовки
## (визуальный тик, HUD, туман). FPS_cpu = 1000 / (физ + proc), считая один
## физкадр на кадр — как в партии на 60 Гц. Окна — для «пика замеса».
## Числа — нижняя граница цены кадра: отрисовку GPU и драйвер headless не видит.

var is_head: bool = true
var peer = null            # хвостовой узел (у головы)
var _ph0: int = 0
var _pr0: int = 0
var phys_us: PackedInt32Array = PackedInt32Array()   # по физкадрам за всё время
var proc_us: PackedInt32Array = PackedInt32Array()   # по кадрам отрисовки
var w_phys: int = 0
var w_phys_n: int = 0
var w_proc: int = 0
var w_proc_n: int = 0
var w_worst: int = 0
var on: bool = false

static func make(root: Node) -> Node:
	var h = load("res://qa_mass_am/FrameClock.gd").new()
	h.is_head = true
	h.process_priority = -100000
	h.process_physics_priority = -100000
	h.name = "FrameClockHead"
	var t = load("res://qa_mass_am/FrameClock.gd").new()
	t.is_head = false
	t.process_priority = 100000
	t.process_physics_priority = 100000
	t.name = "FrameClockTail"
	t.peer = h
	h.peer = t
	root.add_child(h)
	root.add_child(t)
	return h

func _physics_process(_d: float) -> void:
	if is_head:
		_ph0 = Time.get_ticks_usec()
		return
	var h = peer
	if not h.on:
		return
	var us: int = Time.get_ticks_usec() - h._ph0
	h.phys_us.append(us)
	h.w_phys += us
	h.w_phys_n += 1
	h.w_worst = maxi(h.w_worst, us)

func _process(_d: float) -> void:
	if is_head:
		_pr0 = Time.get_ticks_usec()
		return
	var h = peer
	if not h.on:
		return
	var us: int = Time.get_ticks_usec() - h._pr0
	h.proc_us.append(us)
	h.w_proc += us
	h.w_proc_n += 1

## [мс физкадра, мс кадра отрисовки, FPS_cpu, худший физкадр мс] окна; окно сбрасывается
func take_window() -> Array:
	var ph: float = float(w_phys) / float(maxi(w_phys_n, 1)) / 1000.0
	var pr: float = float(w_proc) / float(maxi(w_proc_n, 1)) / 1000.0
	var r: Array = [ph, pr, 1000.0 / maxf(ph + pr, 0.01), float(w_worst) / 1000.0]
	w_phys = 0; w_phys_n = 0; w_proc = 0; w_proc_n = 0; w_worst = 0
	return r

## Итог за весь замер: средний FPS_cpu, 1 % худших (по физкадру + средний proc), худший кадр
func summary() -> Dictionary:
	var n: int = phys_us.size()
	if n == 0:
		return {}
	var s: Array = Array(phys_us)
	s.sort()
	var sum := 0.0
	for v in s:
		sum += float(v)
	var ph: float = sum / float(n) / 1000.0
	var psum := 0.0
	for v in proc_us:
		psum += float(v)
	var pr: float = psum / float(maxi(proc_us.size(), 1)) / 1000.0
	var p99: float = float(s[mini(n - 1, int(float(n) * 0.99))]) / 1000.0
	var worst: float = float(s[n - 1]) / 1000.0
	return {"phys": ph, "proc": pr, "fps": 1000.0 / maxf(ph + pr, 0.01),
		"fps_1low": 1000.0 / maxf(p99 + pr, 0.01), "fps_min": 1000.0 / maxf(worst + pr, 0.01),
		"p99": p99, "worst": worst, "frames": n}
