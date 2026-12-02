extends Node
## Печатает имя, время и состав сохранений игрока (user://), а не стендовых
const _SLM := preload("res://scripts/SaveLoadManager.gd")
func _ready() -> void:
	_SLM.SAVE_DIR = "user://"
	for slot in [6, 7]:
		var p: String = _SLM.AUTOSAVE_PATH.replace("qa_saves/", "") if slot == 0 else _SLM.slot_path(slot)
		if not FileAccess.file_exists(p):
			continue
		var st: Dictionary = _SLM.load_state(slot)
		var meta: Dictionary = st.get("meta", {})
		var cnt := {}
		var u = st.get("units", {})
		if u is Dictionary and (u as Dictionary).has("faction"):
			var types: Array = (u as Dictionary)["types"]
			var ty = (u as Dictionary)["type"]
			var fa = (u as Dictionary)["faction"]
			for i in range(fa.size()):
				var k: String = "%d:%s" % [int(fa[i]), String(types[int(ty[i])]) if int(ty[i]) < types.size() else "?"]
				cnt[k] = int(cnt.get(k, 0)) + 1
		print("СЛОТ %d «%s» сохранён %s, часы партии %.1f мин, бойцов по сторонам %s, ключи units %s" % [slot, String(meta.get("name", "")),
			String(meta.get("saved_at", "")), float(meta.get("match_clock", 0.0)) / 60.0, str(cnt),
			str((u as Dictionary).keys().slice(0, 12)) if u is Dictionary else "-"])
	get_tree().quit()
