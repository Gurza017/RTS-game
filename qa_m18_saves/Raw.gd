extends Node
## Сырые колонки сейва: посты и тела по отрядам игрока — слипание лежит В ФАЙЛЕ
## или появляется при загрузке. <godot> --headless --path . res://qa_m18_saves/Raw.tscn
const _SLM := preload("res://scripts/SaveLoadManager.gd")
func _nn(pts: Array) -> float:
	var out: Array = []
	for i in range(pts.size()):
		var b := INF
		for j in range(pts.size()):
			if j != i:
				b = minf(b, (pts[i] as Vector2).distance_to(pts[j]))
		out.append(b)
	out.sort()
	return float(out[out.size() / 2])
func _rms(pts: Array) -> float:
	var c := Vector2.ZERO
	for p in pts: c += p
	c /= float(pts.size())
	var s := 0.0
	for p in pts: s += (p as Vector2).distance_squared_to(c)
	return sqrt(s / float(pts.size()))
func _ready() -> void:
	_SLM.SAVE_DIR = "user://"
	for slot in [7, 6, 1]:
		var st: Dictionary = _SLM.load_state(slot)
		var u: Dictionary = st.get("units", {})
		var types: Array = u["types"]
		var by: Dictionary = {}
		for i in range(u["faction"].size()):
			if int(u["faction"][i]) != 0 or int(u["squad"][i]) <= 0 or int(u["host"][i]) >= 0:
				continue
			var sid: int = int(u["squad"][i])
			if not by.has(sid):
				by[sid] = {"t": String(types[int(u["type"][i])]), "pos": [], "post": [], "mt": [], "st": {}, "zero": 0, "fl": {}, "tg": 0}
			var d: Dictionary = by[sid]
			(d["pos"] as Array).append(Vector2(u["pos"][i * 3], u["pos"][i * 3 + 2]))
			var pp := Vector2(u["post"][i * 3], u["post"][i * 3 + 2])
			if pp == Vector2.ZERO: d["zero"] = int(d["zero"]) + 1
			(d["post"] as Array).append(pp)
			(d["mt"] as Array).append(Vector2(u["mt"][i * 3], u["mt"][i * 3 + 2]))
			var flg: int = int(u["flags"][i])
			d["fl"][flg] = int(d["fl"].get(flg, 0)) + 1
			if int(u["tgt"][i]) != -1: d["tg"] = int(d["tg"]) + 1
			var s: int = int(u["state"][i])
			d["st"][s] = int(d["st"].get(s, 0)) + 1
		print("═══ СЛОТ %d: отрядов игрока %d" % [slot, by.size()])
		var kinds: Dictionary = {}
		for sid in by:
			var d: Dictionary = by[sid]
			if (d["pos"] as Array).size() < 10:
				continue
			var t: String = d["t"]
			if not kinds.has(t): kinds[t] = []
			(kinds[t] as Array).append([_nn(d["post"]), _nn(d["pos"]), _rms(d["post"]), _rms(d["pos"]), (d["pos"] as Array).size(), sid, d["st"], "цель хода: сосед %.2f, радиус %.2f; флаги %s; с целью удара %d" % [_nn(d["mt"]), _rms(d["mt"]), str(d["fl"]), int(d["tg"])]])
		for t in kinds:
			var rows: Array = kinds[t]
			rows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
			var bad := 0
			for r in rows:
				if float(r[0]) < 0.3: bad += 1
			var all_nn: Array = []
			var far := 0
			var men := 0
			for sid2 in by:
				var d2: Dictionary = by[sid2]
				if String(d2["t"]) != t or (d2["pos"] as Array).size() < 10:
					continue
				var pts: Array = d2["pos"]
				for i2 in range(pts.size()):
					var b2 := INF
					for j2 in range(pts.size()):
						if j2 != i2:
							b2 = minf(b2, (pts[i2] as Vector2).distance_to(pts[j2]))
					all_nn.append(b2)
					men += 1
					if (pts[i2] as Vector2).distance_to((d2["post"] as Array)[i2]) > 3.0:
						far += 1
			all_nn.sort()
			var tight := 0
			for v in all_nn:
				if float(v) < 0.30: tight += 1
			print("  %s: отрядов %d, из них с постами теснее 0.30 м — %d | ТЕЛА В ФАЙЛЕ: n=%d, сосед мед. %.2f, 10-й перц. %.2f, ближе 0.30 м — %.1f %%; дальше 3 м от поста — %d" % [t, rows.size(), bad, men, float(all_nn[all_nn.size() / 2]), float(all_nn[all_nn.size() / 10]), 100.0 * float(tight) / float(men), far])
			for r in rows:
				print("     отряд %d n=%d: сосед поста %.2f, сосед тела %.2f, радиус постов %.2f, тел %.2f, состояния %s, %s" % [int(r[5]), int(r[4]), float(r[0]), float(r[1]), float(r[2]), float(r[3]), str(r[6]), str(r[7])])
	get_tree().quit()
