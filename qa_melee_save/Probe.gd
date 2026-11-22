extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗОНД: РУКОПАШНАЯ НА СЕЙВЕ ВЛАДЕЛЬЦА (ТЗ 21.11.2026, партия .exe 00:44-01:57)
## ═══════════════════════════════════════════════════════════════════════════
## Жалобы: (1) мечники и рыцари под [A] упёрлись в красных копейщиков и не
## рубят; (2) задние ряды мечников в бою отходят назад и возвращаются.
## Грузит слот штатным путём; раз в секунду игрового времени по каждому
## бойцу рода kinds стороны fac:
##   • «СТОИТ»  — враг в reach + 3 м, за 3 с сдвиг < 0.5 м и ни одного удара;
##   • «БЬЁТ ВПУСТУЮ» — удары есть, а здоровье ближних врагов отряда не падает;
##   • «ОТХОД»  — отряд дерётся (кто-то в reach + 1 м от врага), а боец за 3 с
##                отошёл от ближайшего врага на 2+ м, не паникует и не в отходе.
## У эпизода печатается состояние, ветка (_pa_tag при profile_physics), цель,
## замок, коробка, последний приказ (dbg_src — цепочка вызовов command_move).
##   <godot> --headless --path . res://qa_melee_save/Probe.tscn -- slot=1 sec=120
##       [kinds=warrior,swordsman] [fac=0] [am=1] [speed=1] -- knob=profile_physics:1
## am=1 — на 3-й секунде отряды рода kinds получают [A] настоящим кликом
## (SelectionManager.order_at_world) к центру ближайшего красного отряда копейщиков.
const _Save := preload("res://scripts/SaveLoadManager.gd")

var slot := 1
var sec := 120.0
var speed := 1.0
var am := false
var fac := 0
var kinds: PackedStringArray = PackedStringArray(["warrior", "swordsman"])

var _hist: Dictionary = {}       # iid -> [[t, pos, strikes, dfoe]]
var _stand: Dictionary = {}
var _back: Dictionary = {}
var _ep: Dictionary = {}         # вид|род|состояние|ветка -> счёт
var _ex_n: Dictionary = {}       # вид -> примеров напечатано
var _samples := 0
var _near := 0
var _strikes_tot := 0
var _sq_hp: Dictionary = {}      # sid -> [t, сумма HP врагов в 6 м, ударов отряда]
var _dmg_rows: Array = []        # [sid, род, ударов, урон, врагов]

var watch_c := Vector2.ZERO
var watch_r := 0.0
var lite := false

var is_driver := false
func _ready() -> void:
	if is_driver:
		return
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("slot="): slot = int(s.substr(5))
		elif s.begins_with("sec="): sec = float(s.substr(4))
		elif s.begins_with("speed="): speed = float(s.substr(6))
		elif s.begins_with("fac="): fac = int(s.substr(4))
		elif s.begins_with("kinds="): kinds = s.substr(6).split(",")
		elif s == "am=1": am = true
		elif s == "lite=1": lite = true
		elif s.begins_with("watch="):
			var w: PackedStringArray = s.substr(6).split(",")
			if w.size() == 3:
				watch_c = Vector2(float(w[0]), float(w[1]))
				watch_r = float(w[2])
	Unit.dbg_order_src = true
	var qa_dir: String = _Save.SAVE_DIR
	_Save.SAVE_DIR = "user://"
	var err: String = _Save.request_load(get_tree(), slot)
	_Save.SAVE_DIR = qa_dir
	if err != "":
		print("ЗОНД: слот %d не загружен — %s" % [slot, err])
		get_tree().quit(1)
		return
	var drv: Node = load("res://qa_melee_save/Driver.gd").new()
	for k in ["slot", "sec", "speed", "am", "fac", "kinds", "watch_c", "watch_r", "lite"]:
		drv.set(k, get(k))
	drv.set("is_driver", true)
	get_tree().root.add_child.call_deferred(drv)

func watched() -> Array:
	var out: Array = []
	for u in get_tree().get_nodes_in_group(Constants.unit_group(fac)):
		if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead() and kinds.has((u as Unit).stat_id):
			out.append(u)
	return out

func foes() -> Array:
	var out: Array = []
	for f in range(Constants.FACTION_COUNT):
		if f == fac:
			continue
		for u in get_tree().get_nodes_in_group(Constants.unit_group(f)):
			if is_instance_valid(u) and u is Unit and not (u as Unit).is_dead():
				out.append(u)
	return out

static func _d2(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _nearest(p: Vector3, fl: Array) -> Array:
	var best := INF
	var bf: Unit = null
	for e in fl:
		var d: float = _d2(p, (e as Unit).global_position)
		if d < best:
			best = d
			bf = e
	return [best, bf]

func _describe(kind: String, t: float, u: Unit, best: float, bf: Unit, extra: String) -> void:
	var tg: String = String(Unit.PA_TAGS[u._pa_tag]) if u._pa_tag < Unit.PA_TAGS.size() else str(u._pa_tag)
	var cause: String = "отброс/сбит" if (u._fling_left > 0.0 or u._down_until_ms > Unit.game_ms()) else ""
	var src0: String = String(u.get("dbg_src"))
	if src0.length() > 70:
		src0 = src0.substr(0, 70)
	var key: String = "%s|%s|%s|%s|%s|%s" % [kind, u.stat_id, Unit.State.keys()[u.state], tg, cause, src0]
	_ep[key] = int(_ep.get(key, 0)) + 1
	var n: int = int(_ex_n.get(kind, 0))
	if n >= 14:
		return
	_ex_n[kind] = n + 1
	var tgt = u.attack_target
	var td: float = -1.0
	var tgs: String = "нет"
	if is_instance_valid(tgt):
		td = _d2(u.global_position, (tgt as Node3D).global_position)
		tgs = String(tgt.get("stat_id")) if tgt.get("stat_id") != null else "постройка"
	var lk: String = str(u.target_lock) if "target_lock" in u else "?"
	var ex := PackedStringArray()
	ex.append("в_коробке=%s" % str(not GameManager.box.box_of(u.squad_id).is_empty()))
	ex.append("отброс=%.2f" % u._fling_left)
	ex.append("сбит=%s" % str(u._down_until_ms > Unit.game_ms()))
	var mt: Vector3 = u.move_target - u.global_position
	var fv: Vector3 = bf.global_position - u.global_position
	ex.append("ход_от_врага=%s" % str(u.state == Unit.State.MOVING and Vector2(mt.x, mt.z).dot(Vector2(fv.x, fv.z)) < 0.0))
	for k in ["formation_row", "_melee_grip", "_enemy_contact", "_atk_snooze", "_attack_timer", "_mass_hold_until",
			"_disengaging", "_wall_hold", "_ally_wait", "sprinting", "_march_leased", "retreating"]:
		if k in u:
			ex.append("%s=%s" % [k, str(u.get(k))])
	print("%s t=%.0f %s отр%d %s %s | враг %.1f м (%s фр%d) цель %s %.1f м reach %.2f замок=%s приказ_игрока=%s | ход→%.1f м | ветка %s" % [
		kind, t, u.stat_id, u.squad_id, Unit.State.keys()[u.state], extra, best, bf.stat_id, bf.faction, tgs, td,
		u.reach(), lk, str(u.player_order_active()), _d2(u.global_position, u.move_target), tg])
	print("      %s | последний ход: %s → %.1f м от бойца" % [" ".join(ex), String(u.get("dbg_src")),
		_d2(u.global_position, u.get("dbg_goal") as Vector3) if u.get("dbg_goal") != null else -1.0])

func sample(t: float) -> void:
	var fl: Array = foes()
	var mine: Array = watched()
	# Отряды в контакте: кто-то в reach + 1 м от врага
	var fighting: Dictionary = {}
	var info: Dictionary = {}
	for m in mine:
		var u: Unit = m
		var nb: Array = _nearest(u.global_position, fl)
		info[u.get_instance_id()] = nb
		if nb[1] != null and float(nb[0]) <= u.reach() + 1.0:
			fighting[u.squad_id] = true
	for m in mine:
		var u: Unit = m
		var nb: Array = info[u.get_instance_id()]
		var best: float = nb[0]
		var bf: Unit = nb[1]
		var iid: int = u.get_instance_id()
		var stc: int = u._strike_count + u.hits_released
		var h: Array = _hist.get(iid, [])
		h.append([t, u.global_position, stc, best])
		while h.size() > 4:
			h.pop_front()
		_hist[iid] = h
		_samples += 1
		if bf == null or h.size() < 4 or u._panicked:
			continue
		var moved: float = _d2(h[3][1], h[0][1])
		var struck: int = int(h[3][2]) - int(h[0][2])
		if best <= u.reach() + 3.0:
			_near += 1
			_strikes_tot += maxi(struck, 0)
			if moved < 0.5 and struck == 0:
				var n: int = int(_stand.get(iid, 0)) + 1
				_stand[iid] = n
				if n == 1:
					_describe("СТОИТ", t, u, best, bf, "3 с без удара и сдвига")
			else:
				_stand.erase(iid)
		else:
			_stand.erase(iid)
		# Отход в бою: отряд дерётся, боец удалился от ближайшего врага на 2+ м за 3 с
		if fighting.has(u.squad_id) and not u.retreating:
			var away: float = best - float(h[0][3])
			if away >= 2.0 and best < 30.0 and moved >= 1.5:
				var nb2: int = int(_back.get(iid, 0)) + 1
				_back[iid] = nb2
				if nb2 == 1:
					_describe("ОТХОД", t, u, best, bf, "отошёл от врага на %.1f м за 3 с" % away)
			else:
				_back.erase(iid)
	# Урон отряда: здоровье врагов в 6 м от середины отряда за 5 с против ударов
	var by_sq: Dictionary = {}
	for m in mine:
		var u: Unit = m
		if not fighting.has(u.squad_id):
			continue
		if not by_sq.has(u.squad_id):
			by_sq[u.squad_id] = []
		(by_sq[u.squad_id] as Array).append(u)
	for sid in by_sq:
		var mem: Array = by_sq[sid]
		var hp := 0.0
		var nf := 0
		var stc2 := 0
		for u in mem:
			stc2 += (u as Unit)._strike_count + (u as Unit).hits_released
		var seen: Dictionary = {}
		for u in mem:
			for e in fl:
				var eu: Unit = e
				if seen.has(eu.get_instance_id()):
					continue
				if _d2((u as Unit).global_position, eu.global_position) <= (u as Unit).reach() + 1.5:
					seen[eu.get_instance_id()] = true
					hp += eu.current_health
					nf += 1
		var prev: Variant = _sq_hp.get(sid)
		if prev == null or t - float(prev[0]) >= 5.0:
			if prev != null:
				_dmg_rows.append([sid, (mem[0] as Unit).stat_id, stc2 - int(prev[2]), float(prev[1]) - hp, nf, mem.size(),
					String((mem[0] as Unit).stat_id)])
			_sq_hp[sid] = [t, hp, stc2]

func report() -> void:
	print("\n═════ ИТОГ: выборок %d, у врага (reach+3) %d, ударов у врага %d ═════" % [_samples, _near, _strikes_tot])
	var keys: Array = _ep.keys()
	keys.sort_custom(func(a, b): return int(_ep[a]) > int(_ep[b]))
	for k in keys:
		print("   %4d  %s" % [int(_ep[k]), String(k)])
	print("── Урон отрядов в контакте за окна 5 с (ударов / сумма HP врагов в досягаемости «до − после» / врагов в досягаемости / бойцов) ──")
	var agg: Dictionary = {}
	for r in _dmg_rows:
		var k2: String = "%d %s" % [int(r[0]), String(r[1])]
		if not agg.has(k2):
			agg[k2] = [0, 0.0, 0, 0, 0]
		var a: Array = agg[k2]
		a[0] = int(a[0]) + int(r[2])
		a[1] = float(a[1]) + float(r[3])
		a[2] = int(a[2]) + int(r[4])
		a[3] = int(a[3]) + int(r[5])
		a[4] = int(a[4]) + 1
		if int(r[2]) >= 5 and float(r[3]) <= 0.0:
			print("   БЬЁТ ВПУСТУЮ? отряд %s: ударов %d за 5 с, HP врагов в досягаемости %+.0f (врагов %d)" % [k2, int(r[2]), -float(r[3]), int(r[4])])
	for k3 in agg:
		var a2: Array = agg[k3]
		var w: int = maxi(1, int(a2[4]))
		print("   отряд %s: окон %d, ударов %.1f/окно, снято HP %.0f/окно, врагов в досягаемости %.1f, бойцов %.1f" % [
			k3, w, float(a2[0]) / w, float(a2[1]) / w, float(a2[2]) / w, float(a2[3]) / w])
