extends Node
## Разбор сейвов партии 22.12: имя, стороны, постройки, живые красного. Только чтение
const _SLM := preload("res://scripts/SaveLoadManager.gd")
func _short(v: Variant, n: int = 260) -> String:
	return str(v).left(n)
func _ready() -> void:
	_SLM.SAVE_DIR = "user://"
	for slot in [7, 6, 1]:
		var st: Dictionary = _SLM.load_state(slot)
		var meta: Dictionary = st.get("meta", {})
		print("═══ СЛОТ %d meta %s" % [slot, _short(meta, 1500)])
		print("ключи ", st.keys())
		for k in st:
			if k in ["meta", "units"]: continue
			print("  ", k, ": ", _short(st[k], 420))
		var u: Dictionary = st.get("units", {})
		var cnt := {}
		var red: Array = []
		for i in range(u["faction"].size()):
			var t: String = String(u["types"][int(u["type"][i])])
			var f: int = int(u["faction"][i])
			var k2 := "%d:%s" % [f, t]
			cnt[k2] = int(cnt.get(k2, 0)) + 1
			if f == 1 and slot != 7 and red.size() < 40:
				red.append("%s (%.0f,%.0f) st%d host%d" % [t, u["pos"][i * 3], u["pos"][i * 3 + 2], int(u["state"][i]), int(u["host"][i])])
		print("  БОЙЦЫ ", cnt)
		print("  КРАСНЫЕ ", red)
		var bs: Variant = st.get("buildings", [])
		if bs is Array:
			var bc := {}
			for b in bs:
				var kk := "%s:%s" % [str((b as Dictionary).get("faction", "?")), str((b as Dictionary).get("id", (b as Dictionary).get("kind", (b as Dictionary).get("type", "?"))))]
				bc[kk] = int(bc.get(kk, 0)) + 1
			print("  ПОСТРОЙКИ ", bc)
	get_tree().quit()
