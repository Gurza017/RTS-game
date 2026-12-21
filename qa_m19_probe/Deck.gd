extends "res://qa_m19_01_roof_rows/Test.gd"
func _init() -> void:
	STAND = "qa_m19_probe_deck"
func _cases() -> void:
	var at: Vector3 = flat_spot(120.0, 60.0)
	for sc in ["res://scripts/Barracks.gd", "res://scripts/Castle.gd"]:
		var b := _bld(sc, P, at + Vector3(20 if sc.contains("Barr") else 85, 0, 20)) as Castle
		await frames(8)
		b.def_apply(3)
		await frames(8)
		var roof = b.get("_roof")
		var q: Vector2 = roof._quad_size()
		var deck: Array = _GS.evo_deck(String(b.call("evo_art_key")), int(b.call("evo_art_level")))
		var mx: float = q.x / float(deck[0])
		var my: float = q.y * 1.0 / float(deck[1])
		print("DECK ", sc, " quad ", q, " deck ", deck, " mx ", mx, " my(no stretch) ", my, " dx_px ", _RG.GRID_DX / mx, " cap ", roof.cap, " men ", b.roof_men_now())
