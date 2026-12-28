extends "res://qa_m23_saves/Spot.gd"
## Цена выпуска по частям: место, вынос на карту, приказ, разметка, [A] у флажка; и блок у занятого флажка
func _run() -> void:
	for i in range(30): await get_tree().physics_frame
	var G = GameManager
	for b in get_tree().get_nodes_in_group("player_buildings"):
		if not (b is Castle) or not (b as Castle).is_stronghold(): continue
		var c := b as Castle
		var sids: Array = []
		for sid in G.squads.keys():
			var sq: Dictionary = G.squads[sid]
			if int(sq["faction"]) == 0 and String(sq["type"]) == "spearman" and (sq["members"] as Array).size() >= 40 and sids.size() < 8: sids.append(int(sid))
		var gate: Vector3 = c._gate_position()
		for sid in sids:
			var ms: Array = G.squad_members(sid)
			for m in ms: c.absorb_unit(m)
			await get_tree().physics_frame
			var t0 := Time.get_ticks_usec()
			var dest: Vector3 = G.free_squad_spot(sid, c.rally_point if c.has_rally else gate)
			var a := _ms(t0); t0 = Time.get_ticks_usec()
			for i in range(ms.size()): c.release_unit(ms[i], gate + Vector3(float(i % 8) * 0.7, 0, float(i / 8) * 0.7))
			var r := _ms(t0); t0 = Time.get_ticks_usec()
			var sl: Array = []
			for i in range(ms.size()):
				var off := Vector3(float(i % 8) * 0.7, 0, float(i / 8) * 0.7)
				(ms[i] as Unit).command_move(dest + off, false, Vector3.BACK, false, false, true)
				sl.append(dest + off)
			var o := _ms(t0); t0 = Time.get_ticks_usec()
			G.squad_set_formation(sid, sl, Vector3.BACK, false)
			var f := _ms(t0); t0 = Time.get_ticks_usec()
			G.rally_attack_move(sid, 0)
			print("ЧАСТИ n=%d: место %.1f, вынос %.1f, приказ %.1f, разметка %.1f, [A] у флажка %.1f мс" % [ms.size(), a, r, o, f, _ms(t0)])
			await get_tree().physics_frame
	# флажок в гуще армии
	for b in get_tree().get_nodes_in_group("player_buildings"):
		var bl := b as Building
		if bl == null or bl.get("production_queue") == null: continue
		if not (bl is Castle or bl is Barracks): continue
		for q in range(3):
			var sid2: int = G.new_squad(0, "spearman")
			var best := Vector3.ZERO
			var bn := -1
			for k in G.squads.keys():
				if int(G.squads[k]["faction"]) != 0: continue
				var cc: Vector3 = G._squad_spot_centre(int(k)) if (G.squads[k]["members"] as Array).size() > 20 else Vector3.INF
				if not cc.is_finite(): continue
				var n := 0
				for k2 in G.squads.keys():
					if int(G.squads[k2]["faction"]) == 0 and (G.squads[k2]["members"] as Array).size() > 10:
						var c3: Vector3 = G._squad_spot_centre(int(k2))
						if c3.is_finite() and c3.distance_to(cc) < 20.0: n += 1
				if n > bn: bn = n; best = cc
			var wr: float = sqrt(60.0) * 0.5 * G.SQUAD_SPOT_SPACING + 0.4
			if _Opt.spot_memo: G.spot_memo_begin()
			var t0 := Time.get_ticks_usec()
			var s1: Vector3 = G.free_squad_spot(sid2, best, {}, wr)
			var t1 := _ms(t0); t0 = Time.get_ticks_usec()
			var s2: Vector3 = bl._rally_block_spot(sid2, best, wr, s1)
			print("ЗАНЯТЫЙ ФЛАЖОК %s (рядом %d отрядов): место %.1f мс, блок %.1f мс → (%.2f,%.2f) / (%.2f,%.2f)" % [bl.building_id, bn, t1, _ms(t0), s1.x, s1.z, s2.x, s2.z])
			if _Opt.spot_memo: G.spot_memo_end()
			G.squads.erase(sid2)
	get_tree().quit()
