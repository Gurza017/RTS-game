extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: КОННИЦА НА СЕЙВЕ ВЛАДЕЛЬЦА (ТЗ 20.11.2026) — «не дерётся, стоит»
## ═══════════════════════════════════════════════════════════════════════════
## Грузит слот штатным путём, раз в секунду игрового времени смотрит каждого
## всадника/свиновсадника: ближайший чужой, сдвиг за окно, удары за окно.
## «Стоит» — живой, не паникует, враг в пределах reach + 3 м, за 3 с не
## сдвинулся на 0.5 м и не ударил. Печатает эпизоды с признаками и сводку.
##   <godot> --headless --path . res://qa_cav_save/Probe.tscn -- slot=1 sec=180 [speed=2] [am=1]
## am=1 — на 5-й секунде вся конница игрока получает [A] на ближайший чужой отряд
const _Save := preload("res://scripts/SaveLoadManager.gd")

var slot := 1
var sec := 180.0
var speed := 1.0
var am := false
var _hist: Dictionary = {}     # iid -> Array[[t, pos, strikes]]
var _stand: Dictionary = {}    # iid -> секунд подряд «стоит»
var _episodes: int = 0
var _ep_by: Dictionary = {}
var _samples: int = 0
var _fighting: int = 0
var _examples: int = 0

var is_driver := false
func _ready() -> void:
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
		elif s.begins_with("speed="): speed = float(s.substr(6))
		elif s == "am=1": am = true
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот %d не загружен — %s" % [slot, err])
		get_tree().quit(1)
		return
	# Сам зонд — текущая сцена и уйдёт при смене; живёт водитель на корне
	var drv: Node = load("res://qa_cav_save/Driver.gd").new()
	drv.set("is_driver", true)
	drv.set("slot", slot)
	drv.set("sec", sec)
	drv.set("speed", speed)
	drv.set("am", am)
	get_tree().root.add_child.call_deferred(drv)

func cavalry() -> Array:
	var out: Array = []
	for f in range(Constants.FACTION_COUNT):
		for u in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead() and (u as Unit).is_cavalry():
				out.append(u)
	return out

func foes_of(fac: int) -> Array:
	var out: Array = []
	for f in range(Constants.FACTION_COUNT):
		if f == fac:
			continue
		for u in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
				out.append(u)
	return out

func sample(t: float) -> void:
	var cav: Array = cavalry()
	var foes_cache: Dictionary = {}
	for c in cav:
		var u: Unit = c
		var fac: int = u.faction
		if not foes_cache.has(fac):
			foes_cache[fac] = foes_of(fac)
		var best := INF
		var bf: Unit = null
		var p: Vector3 = u.global_position
		for e in foes_cache[fac]:
			var d: float = Vector2(p.x - (e as Unit).global_position.x, p.z - (e as Unit).global_position.z).length()
			if d < best:
				best = d
				bf = e
		var iid: int = u.get_instance_id()
		var h: Array = _hist.get(iid, [])
		h.append([t, p, u._strike_count + u.hits_released])
		while h.size() > 4:
			h.pop_front()
		_hist[iid] = h
		_samples += 1
		if bf == null or best > u.reach() + 3.0:
			_stand.erase(iid)
			continue
		_fighting += 1
		if h.size() < 4 or u._panicked:
			continue
		var moved: float = (h[3][1] as Vector3).distance_to(h[0][1] as Vector3)
		var struck: int = int(h[3][2]) - int(h[0][2])
		if moved < 0.5 and struck == 0:
			var n: int = int(_stand.get(iid, 0)) + 1
			_stand[iid] = n
			if n == 1:
				_episodes += 1
				var key: String = "%s|%s|%s" % [u.stat_id, Unit.State.keys()[u.state],
					"цель" if is_instance_valid(u.attack_target) else "без цели"]
				_ep_by[key] = int(_ep_by.get(key, 0)) + 1
				if _examples < 25:
					_examples += 1
					var tgt = u.attack_target
					var td: float = -1.0
					if is_instance_valid(tgt):
						td = Vector2(p.x - tgt.global_position.x, p.z - tgt.global_position.z).length()
					print("СТОИТ t=%.0f %s фр%d отр%d %s враг %.1f м (%s) цель %.1f м reach %.1f бег=%s откат=%d мс разгон_до=%d приказ=%s скорость=%.2f" % [
						t, u.stat_id, fac, u.squad_id, Unit.State.keys()[u.state], best, bf.stat_id, td, u.reach(),
						str(u.sprinting), maxi(0, u.charge_cd_end() - Unit.game_ms()),
						maxi(0, u.no_charge_until_ms - Unit.game_ms()), str(u.player_order_active()),
						u.velocity.length() if "velocity" in u else -1.0])
					var tg: String = String(Unit.PA_TAGS[u._pa_tag]) if u._pa_tag < Unit.PA_TAGS.size() else str(u._pa_tag)
					var ex: PackedStringArray = PackedStringArray()
					for k in ["_melee_grip", "_enemy_contact", "_atk_snooze", "_attack_timer", "is_charging", "_shock_squad", "_box_hold", "_mass_hold_until", "_tr_in", "_charge_follow", "_march_leased", "target_lock", "_disengaging", "_wall_hold", "_ally_wait"]:
						if k in u:
							ex.append("%s=%s" % [k, str(u.get(k))])
					print("      ветка %s | %s" % [tg, " ".join(ex)])
		else:
			_stand.erase(iid)

## ── ХОДОКИ: туши и гоблины-копейщики (ТЗ 20.11.2026: «туши тормозят и идут задом»)
var _wk: Dictionary = {}       # iid -> [t, pos]
var _wk_stat: Dictionary = {}  # род -> [выборок, сумма доли скорости, зеркало не по ходу, медленнее 60 %]
var _wk_ex: int = 0
func sample_walk(t: float) -> void:
	if not GameManager.camera_axes_valid():
		return
	var cr: Vector3 = GameManager.camera_right()
	for u0 in get_tree().get_nodes_in_group(Constants.unit_group(Constants.FACTION_GOBLIN)):
		if not is_instance_valid(u0) or not (u0 is Unit):
			continue
		var u: Unit = u0
		if u.is_dead() or not (u.stat_id == "big_goblin" or u.stat_id == "goblin_spearman"):
			continue
		var iid: int = u.get_instance_id()
		var p: Vector3 = u.global_position
		var prev: Variant = _wk.get(iid)
		_wk[iid] = [t, p]
		if prev == null or u.state != Unit.State.MOVING or u._panicked:
			continue
		var dt: float = t - float(prev[0])
		if dt <= 0.0:
			continue
		var dv: Vector3 = p - (prev[1] as Vector3)
		dv.y = 0.0
		var spd: float = dv.length() / dt
		var full: float = maxf(u.move_speed, 0.01)
		var st: Array = _wk_stat.get(u.stat_id, [0, 0.0, 0, 0])
		st[0] = int(st[0]) + 1
		st[1] = float(st[1]) + spd / full
		if spd < full * 0.6:
			st[3] = int(st[3]) + 1
		if dv.length() > 0.5:
			var side: float = cr.dot(dv.normalized())
			if (side < -0.3 and not u._flip_h_state) or (side > 0.3 and u._flip_h_state):
				st[2] = int(st[2]) + 1
				if u.stat_id == "big_goblin" and _wk_ex < 12:
					_wk_ex += 1
					print("ТУША ЗЕРКАЛО t=%.0f отр%d ход %s side %.2f flip %s взгляд %s mv_dir %s mv_moving %s" % [
						t, u.squad_id, str(dv.normalized()), side, str(u._flip_h_state), str(u._facing), str(u._mv_dir), str(u._mv_moving)])
		if u.stat_id == "big_goblin" and spd < full * 0.6 and _wk_ex < 24:
			_wk_ex += 1
			print("ТУША МЕДЛЕННО t=%.0f отр%d %.2f из %.2f м/с бег=%s темп=%.2f приказ_ход=%s цель=%s" % [
				t, u.squad_id, spd, full, str(u.sprinting), u.pace_mult,
				str(u.move_target), str(is_instance_valid(u.attack_target))])

func report() -> void:
	for k in _wk_stat:
		var st: Array = _wk_stat[k]
		var n: int = maxi(1, int(st[0]))
		print("ИТОГ ХОДОКОВ %s: выборок %d, средняя доля скорости %.2f, медленнее 60 %%: %.0f %%, зеркало против хода: %.0f %%" % [
			k, int(st[0]), float(st[1]) / float(n), 100.0 * float(st[3]) / float(n), 100.0 * float(st[2]) / float(n)])
	print("ИТОГ КОННИЦЫ: выборок %d, у врага %d, эпизодов «стоит ≥3 с» %d" % [_samples, _fighting, _episodes])
	for k in _ep_by:
		print("   %s: %d" % [k, int(_ep_by[k])])
