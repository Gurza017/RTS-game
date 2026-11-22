extends Node

## СТЕНД: ЭКРАН ПОРАЖЕНИЯ (ТЗ 18.11.2026) — лёгкая дымка вместо сплошной
## заливки, четыре кнопки (заново / загрузить / в меню / выход), «Назад» из
## окна загрузки возвращает на экран поражения, партия не на паузе.
## Запуск: godot --headless --path . res://qa_defeat_ui/Test.tscn

var main: Node = null
var _pass := 0
var _fail := 0

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	print("═════ ИТОГ qa_defeat_ui: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()

func _buttons(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is BaseButton and (c as Control).visible:
			out.append(c)
		_buttons(c, out)

func _find(n: Node, nm: String) -> Node:
	for c in n.get_children():
		if String(c.name) == nm:
			return c
		var r: Node = _find(c, nm)
		if r != null:
			return r
	return null

func _run() -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	for i in range(30):
		await get_tree().physics_frame
	var hud = main.hud
	hud.show_defeat()
	await get_tree().process_frame
	var ov: Control = hud._overlay
	verdict("A1 подложка есть и почти прозрачна (альфа ≤ 0.3)", ov is ColorRect and (ov as ColorRect).color.a <= 0.3,
		"альфа %.2f" % ((ov as ColorRect).color.a if ov is ColorRect else -1.0))
	var bs: Array = []
	_buttons(ov, bs)
	verdict("A2 кнопок четыре", bs.size() == 4, "%d" % bs.size())
	verdict("A3 есть «Загрузить игру» и «Выйти в меню»", _find(ov, "DefeatLoad") != null and _find(ov, "DefeatMenu") != null)
	verdict("A4 партия не на паузе — карта живёт", not get_tree().paused)
	(_find(ov, "DefeatLoad") as BaseButton).pressed.emit()
	await get_tree().process_frame
	var back: Node = _find(hud._overlay, "SaveBack")
	verdict("B1 «Загрузить игру» открывает окно слотов", back != null)
	if back != null:
		(back as BaseButton).pressed.emit()
		await get_tree().process_frame
		verdict("B2 «Назад» возвращает экран поражения, а не паузу",
			_find(hud._overlay, "DefeatColumn") != null and _find(hud._overlay, "PauseColumn") == null and not get_tree().paused)
	_finish()
