extends Node
## Сборка Main 2 и Main 3 (scripts/map/MainMaps.gd → res://maps) и превью PNG в out=
##   <godot> --headless --path . res://qa_m21_maps/Build.tscn -- out=<папка>
const _CMap := preload("res://scripts/map/CustomMap.gd")
const _Kit := preload("res://scripts/map/MainMaps.gd")
const _Prev := preload("res://scripts/map/MapPreview.gd")

func _ready() -> void:
	var out := ""
	var only := ""        # -- "only=Main 4": прочие карты не пересобираются
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("out="): out = String(a).trim_prefix("out=")
		if String(a).begins_with("only="): only = String(a).trim_prefix("only=")
	for nm in _Kit.TITLES:
		if only != "" and nm != only: continue
		var m: Dictionary = _Kit.build(String(nm))
		var f := FileAccess.open("res://maps/" + String(nm) + _CMap.EXT, FileAccess.WRITE)
		f.store_string(_CMap.to_json(m))
		f.close()
	for nm2 in ["Main", "Main 2", "Main 3", "Main 4"]:
		var back: Dictionary = _CMap.from_json(FileAccess.get_file_as_string("res://maps/" + String(nm2) + _CMap.EXT))
		var cnt := {}
		for o in back.get("objects", []): cnt[o["t"]] = int(cnt.get(o["t"], 0)) + 1
		print("КАРТА %s: годна %s, правок чистки %d, %s, %s" % [nm2, _CMap.valid(back), _CMap.sanitize_fixes, _Prev.caption_of(back).replace("\n", " | "), str(cnt)])
		if out != "": _Prev.image_of(back).save_png(out + "/map_" + String(nm2).replace(" ", "") + ".png")
	get_tree().quit()
