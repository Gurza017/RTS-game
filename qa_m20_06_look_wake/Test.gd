extends "res://qa_lib/Base.gd"
## МАТРИЦА 21.12.2026, правка 6: РАЗВОРОТ ВЗГЛЯДА БУДИТ КАРТИНКУ, ТОЛЬКО ЕСЛИ
## МЕНЯЕТ ЕЁ (ручка look_wake_by_sprite).
## Тихую строку будил любой поворот взгляда больше 20°. У строки под ядром
## (мечники, лучники, конница, орда — ленту и зеркало на ходу ведёт ядро) от
## взгляда зависит только зеркало влево-вправо с мёртвой зоной ±15° от оси
## камеры: поворот без смены стороны картинку не меняет. Копейщик с
## направленными листами берёт сектор по курсу отряда — ему оставлено прежнее
## правило 20° (первая версия правки давала у него «не то» зеркало под арендой марша).
##   A1-A4 — зеркало: та же сторона и мёртвая зона не будят, другая сторона — будит;
##   A5 — стоящему зеркало заморожено, взгляд его не будит;
##   B  — копейщик с направленными листами не под ядром: правило для него прежнее;
##   D  — на марше зигзагом пробуждений по развороту взгляда с ручкой меньше, чем без неё (A/B);
##   E  — отряды после зигзага стоят на постах при обеих ручках (поведение не тронуто).
## Картинку судит оконный qa_visual_smoke/Shot.
## godot --headless --path . res://qa_m20_06_look_wake/Test.tscn -- nowait=1

func _init() -> void:
	STAND = "qa_m20_06_look_wake"

## Зигзаг: четыре приказа под углом; счёт пробуждений по развороту взгляда
func _zigzag(men: Array, o: Vector3) -> Array:
	_Opt.vis_why_reset()
	for to in [o + Vector3(30, 0, 4), o + Vector3(34, 0, 30), o + Vector3(6, 0, 34), o + Vector3(4, 0, 6)]:
		_select(men)
		await frames(2)
		main.selection_manager.order_at_world(to, false)
		for i in range(36):
			await pf(10)
	# Последний переход — до остановки
	for i in range(240):
		await pf(10)
		var mv := 0
		for u in men:
			if u != null and is_instance_valid(u) and (u as Unit).state == Unit.State.MOVING:
				mv += 1
		if mv == 0:
			break
	var off := 0.0
	for u in men:
		if u != null and is_instance_valid(u):
			var un := u as Unit
			off = maxf(off, Vector2(un.position.x - un.post_pos.x, un.position.z - un.post_pos.z).length())
	return [int(_Opt.vis_why[16]), off]

func _cases() -> void:
	var o: Vector3 = flat_spot(90.0, 70.0) + Vector3(15, 0, 15)
	main._clear_area_of_resources(o + Vector3(20, 0, 20), 70.0)
	var men: Array = []
	var kinds := ["warrior", "archer", "spearman", "warrior"]
	for k in range(4):
		var sid: int = _squad(kinds[k], P, o + Vector3(float(k % 2) * 6.0, 0, float(k / 2) * 6.0), 30, 6)
		men.append_array(_members(sid))
	await frames(10)
	var was: bool = _Opt.look_wake_by_sprite
	verdict("0 оси камеры известны (иначе правило не работает)", GameManager.camera_axes_valid())
	var cr: Vector3 = GameManager.camera_right()
	cr.y = 0.0
	cr = cr.normalized()
	var up := Vector3(-cr.z, 0.0, cr.x)          # поперёк оси камеры, в плоскости земли
	var wr := men[0] as Unit
	var keep_flip: bool = wr._flip_h_state
	var keep_mv: bool = wr._mv_moving
	wr._mv_moving = true                          # стоящему зеркало заморожено — судим идущего
	wr._flip_h_state = false                      # смотрит вправо
	verdict("A1 взгляд на ту же сторону зеркало не меняет", not wr._look_pic_differs(cr) and not wr._look_pic_differs((cr + up * 0.8).normalized()))
	verdict("A2 взгляд в мёртвой зоне (почти поперёк экрана) не будит", not wr._look_pic_differs((up - cr * 0.1).normalized()))
	verdict("A3 взгляд на другую сторону будит", wr._look_pic_differs(-cr) and wr._look_pic_differs((up - cr * 0.6).normalized()))
	wr._flip_h_state = true
	verdict("A4 для зеркального — наоборот", wr._look_pic_differs(cr) and not wr._look_pic_differs(-cr))
	wr._mv_moving = false
	verdict("A5 стоящему зеркало заморожено — взгляд не будит", not wr._look_pic_differs(cr) and not wr._look_pic_differs(-cr))
	wr._mv_moving = keep_mv
	wr._flip_h_state = keep_flip
	var sp: Spearman = null
	for u in men:
		if u is Spearman:
			sp = u as Spearman
			break
	verdict("0б мечник — строка под ядром (правило картинки к нему применимо)", wr._look_bound())
	verdict("B копейщик с направленными листами не под ядром — ему прежнее правило 20°", sp != null and not sp._look_bound())
	# Марш зигзагом: без ручки, с ручкой, снова без
	_Opt.vis_meter = true
	_Opt.look_wake_by_sprite = false
	await _zigzag(men, o)
	var a1: Array = await _zigzag(men, o)
	_Opt.look_wake_by_sprite = true
	var b1: Array = await _zigzag(men, o)
	_Opt.look_wake_by_sprite = false
	var a2: Array = await _zigzag(men, o)
	_Opt.vis_meter = false
	_Opt.look_wake_by_sprite = was
	var off_w: float = float(int(a1[0]) + int(a2[0])) * 0.5
	print("  зигзаг: пробуждений по развороту без ручки %d и %d, с ручкой %d" % [int(a1[0]), int(a2[0]), int(b1[0])])
	verdict("D пробуждений по развороту взгляда с ручкой меньше, чем без неё (≤ 80 %)", float(int(b1[0])) <= off_w * 0.8, "%d против %.0f" % [int(b1[0]), off_w])
	verdict("E после зигзага отряды на постах при обеих ручках (≤ 1.0 м)", float(b1[1]) <= 1.0 and float(a2[1]) <= 1.0, "%.2f и %.2f м" % [float(b1[1]), float(a2[1])])
