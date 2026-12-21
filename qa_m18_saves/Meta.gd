extends Node
## Печатает имя, время и состав сохранений игрока (user://): стороны, роды, отряды
const _SLM := preload("res://scripts/SaveLoadManager.gd")
func _ready() -> void:
	_SLM.SAVE_DIR = "user://"
	for slot in [1, 6, 7]:
		var p: String = _SLM.slot_path(slot)
		if not FileAccess.file_exists(p):
			print("СЛОТ %d нет файла %s" % [slot, p])
			continue
		var st: Dictionary = _SLM.load_state(slot)
		var meta: Dictionary = st.get("meta", {})
		var cnt := {}
		var sq := {}
		var u = st.get("units", {})
		if u is Dictionary and (u as Dictionary).has("faction"):
			var types: Array = (u as Dictionary)["types"]
			var ty = (u as Dictionary)["type"]
			var fa = (u as Dictionary)["faction"]
			var sids = (u as Dictionary).get("squad", null)
			for i in range(fa.size()):
				var k: String = "%d:%s" % [int(fa[i]), String(types[int(ty[i])]) if int(ty[i]) < types.size() else "?"]
				cnt[k] = int(cnt.get(k, 0)) + 1
				if sids != null and int(sids[i]) > 0:
					var f: int = int(fa[i])
					if not sq.has(f): sq[f] = {}
					(sq[f] as Dictionary)[int(sids[i])] = 1
		var sqn := {}
		for f in sq: sqn[f] = (sq[f] as Dictionary).size()
		print("СЛОТ %d «%s» сохранён %s, часы %.1f мин, сложность %s, карта %s" % [slot, String(meta.get("name", "")),
			String(meta.get("saved_at", "")), float(meta.get("match_clock", 0.0)) / 60.0, str(meta.get("difficulty", "?")), str(meta.get("map", meta.get("custom_map", "")))])
		print("   отрядов по сторонам %s" % str(sqn))
		var ks: Array = cnt.keys(); ks.sort()
		print("   бойцов: " + ", ".join(ks.map(func(k): return "%s=%d" % [k, cnt[k]])))
		print("   ключи units: %s" % str((u as Dictionary).keys()) if u is Dictionary else "-")
	get_tree().quit()
