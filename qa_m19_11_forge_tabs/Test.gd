extends "res://qa_lib/Base.gd"
## МАТРИЦА 19.12.2026, правка 11: КУЗНИЦА — ВКЛАДКА «БАШНИ».
## Вкладка стоит сразу после лучников; её значок — пустая башня цвета игрока
## (рисунок постройки, без лучников и баллисты); описания узлов вкладки —
## короткие, без «по постройкам ещё ×1.5». Сами эффекты узлов не тронуты.
## A/B: knob=forge_tab_order:0 — вкладка последняя, значок прежний.
## godot --headless --path . res://qa_m19_11_forge_tabs/Test.tscn -- nowait=1
const _Forge := preload("res://scripts/forge_config.gd")
const _TT := preload("res://scripts/defense/TowerTech.gd")

func _init() -> void:
	STAND = "qa_m19_11_forge_tabs"

func _cases() -> void:
	var on: bool = _Opt.forge_tab_order
	print("forge_tab_order = ", on)
	var tabs: Array = _Forge.visible_tabs()
	var it: int = tabs.find("tower")
	var ia: int = tabs.find("archer")
	print("  вкладки: ", tabs)
	if on:
		verdict("A1 «Башни» — сразу после лучников", it >= 0 and it == ia + 1, "место %d, лучники %d" % [it, ia])
	else:
		verdict("A1 (ручка выкл.) «Башни» — последней", it == tabs.size() - 1, "место %d из %d" % [it, tabs.size()])
	verdict("A2 состав вкладок тот же (каждая один раз)", tabs.count("tower") == 1 and tabs.count("archer") == 1 and tabs.count("worker") == 1, str(tabs.size()))
	# Значок вкладки
	var sm := _bld("res://scripts/Smithy.gd", P, Vector3(120, 0, 120))
	await frames(6)
	_select([sm])
	await pf(6)
	main.hud.call("show_forge", sm)
	await pf(8)
	var tex: Texture2D = main.hud.call("forge_tower_tab_tex")
	var want: String = _GS.evo_sprite(GameManager.color_of(P), "tower_archer", 1)
	var src: String = ""
	if tex is AtlasTexture:
		src = (tex as AtlasTexture).atlas.resource_path
	elif tex != null:
		src = tex.resource_path
	verdict("B1 рисунок пустой башни цвета игрока найден", tex != null and src == want, src)
	var found := false
	var st: Array = [main.hud]
	while not st.is_empty():
		var n: Node = st.pop_back()
		if n is TextureRect and (n as TextureRect).texture == tex and (n as CanvasItem).is_visible_in_tree():
			found = true
		for c in n.get_children():
			st.append(c)
	if on:
		verdict("B2 на вкладке кузницы стоит именно он", found, "")
	else:
		verdict("B2 (ручка выкл.) на вкладке прежний значок", not found, "")
	# Описания
	var nodes: Dictionary = _Forge.UNITS.get("tower", {})
	var bad: Array = []
	var longest := 0
	for cell in nodes:
		var d: String = String((nodes[cell] as Dictionary).get("desc", ""))
		longest = maxi(longest, d.length())
		if d.contains("×1.5") or d.contains("ещё ×") or d.contains("(если") or d.contains("доля запаса"):
			bad.append(cell)
	verdict("C1 описания вкладки «Башни» без оговорок и «×1.5»", bad.is_empty() and nodes.size() >= 9, "узлов %d, с оговорками %s" % [nodes.size(), str(bad)])
	verdict("C2 описания короткие (≤ 90 знаков)", longest <= 90, "самое длинное %d" % longest)
