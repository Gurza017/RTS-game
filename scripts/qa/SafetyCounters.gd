extends RefCounted
## Счётчики срабатывания страховок движения (ТЗ 23.11.2026): вызволение
## Unit._unstick, вынос из непроходимого GameManager._sweep_trapped, вынос
## точки из кармана лесной стены (nav_pocket_out), am_landed_guard командира.
## Страховки НЕ выключаются — стенд только печатает, как часто они нужны.
## snap() — снимок в начале, line(snap0, sm) — строка «[СЧЁТЧИКИ] …» за прогон.

static func snap(sm = null) -> Dictionary:
	var lost := 0
	if sm != null and sm.has_method("squad_commander"):
		var c = sm.squad_commander()
		if c != null and c.get("landed_lost") != null:
			lost = int(c.get("landed_lost"))
	var mv: PackedInt32Array = GameManager.np_moves
	return {
		"unstick": Unit.unstuck_total,
		"giveup": Unit.unstuck_giveups,
		"trap": int(GameManager.trap_pushes),
		"pocket": int(GameManager.np_pocket_moves),
		"np_unstick": int(mv[GameManager.NP_WHO_UNSTICK]),
		"np_squad": int(mv[GameManager.NP_WHO_SQUAD]),
		"np_land": int(mv[GameManager.NP_WHO_LAND]),
		"landed": lost,
	}

static func line(s0: Dictionary, sm = null) -> String:
	var s1: Dictionary = snap(sm)
	return "[СЧЁТЧИКИ] unstick=%d (сдался %d) sweep_trapped=%d nav_pocket=%d (вынос точки: unstick %d, squad %d, land %d) landed_guard=%d" % [
		int(s1["unstick"]) - int(s0.get("unstick", 0)), int(s1["giveup"]) - int(s0.get("giveup", 0)),
		int(s1["trap"]) - int(s0.get("trap", 0)), int(s1["pocket"]) - int(s0.get("pocket", 0)),
		int(s1["np_unstick"]) - int(s0.get("np_unstick", 0)), int(s1["np_squad"]) - int(s0.get("np_squad", 0)),
		int(s1["np_land"]) - int(s0.get("np_land", 0)), int(s1["landed"]) - int(s0.get("landed", 0))]
