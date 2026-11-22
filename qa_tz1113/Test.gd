extends Node
## ═══════════════════════════════════════════════════════════════════════════
## QA_TZ1113 — ТЗ 13.11.2026, звуковой пакет и пыль столкновения. Headless.
## ═══════════════════════════════════════════════════════════════════════════
## A — банки: angry1 — рык схватки, angry2-4 — пуш (−30 % к рыку ярости),
##     нарезка речи «Attack!»/«Shields up!», рыки босса, замах мечей громче
##     и не громче попадания, «Door Close» на приказ по зданию
## B — окна реплик отряда по слотам не глушат друг друга
## C — рык схватки и голос пуша: только рыцари/двуручники (письмо 15.11.2026,
##     roar_knights_only), реже в 2-3 раза (roar_rare); ручки выключают
## D — столкновение «стенка на стенку»: контакт → сгусток пыли; «Attack!» —
##     только на приказ ПКМ (15.11.2026, speech_attack_order), не на контакте;
##     ручки clash_fx/speech_voice выключают
## E — «Shields up!» при «Защите» мечников, не у копейщиков
## F — Свинобосс: рыки boss_grunt, чаще на 20 %
## G — подтверждение приказа рабочим — «Door Close»
## Ручки: only=abcdefg

const _Opt := preload("res://scripts/perf_config.gd")
const _GobCfg := preload("res://scripts/goblin/goblin_config.gd")
const F := Constants.FACTION_PLAYER
const R := Constants.FACTION_ENEMY
const GOB := Constants.FACTION_GOBLIN

var main = null
var _pass := 0
var _fail := 0
var _log: Array = []
var _only := "abcdefgh"
var _done := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("only="):
			_only = String(a).substr(5)
	call_deferred("_run")
	get_tree().create_timer(400.0).timeout.connect(func():
		print("  СТОРОЖ: стенд не завершился за 400 с")
		_finish())

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else:  _fail += 1
	_log.append([t, ok])
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func _finish() -> void:
	if _done:
		return
	_done = true
	print("\n═════ ИТОГ qa_tz1113: прошло %d, провалов: %d ═════" % [_pass, _fail])
	for l in _log:
		if not bool(l[1]):
			print("  НЕ ПРОШЛО: %s" % String(l[0]))
	get_tree().quit()

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func _unit(uid: String, f: int, at: Vector3) -> Unit:
	var u: Unit = Building.PRELOAD_SCENES[uid].instantiate()
	u.faction = f
	main.world_add(u)
	u.global_position = Vector3(at.x, GameManager.get_terrain_height(at.x, at.z), at.z)
	u.sync_row()
	u.post_pos = u.global_position
	return u

func _squad(uid: String, f: int, at: Vector3, n: int, cols: int = 6) -> int:
	var sid: int = GameManager.new_squad(f, uid)
	for i in range(n):
		var p: Vector3 = at + Vector3((float(i % cols) - float(cols - 1) * 0.5) * 0.65, 0.0, float(i / cols) * 0.65)
		GameManager.add_to_squad(sid, _unit(uid, f, p))
	return sid

func _members(sid: int) -> Array:
	var o: Array = []
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return o
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			o.append(m)
	return o

func _kill(sids: Array) -> void:
	for s in sids:
		for u in _members(int(s)):
			(u as Unit).take_damage(1.0e12)

func _wipe(at: Vector3, r: float) -> void:
	main._clear_area_of_resources(at, r)
	main._clear_trees(at, r)
	for u in GameManager._live_units.duplicate():
		if is_instance_valid(u) and not (u as Unit).is_dead() \
				and (u as Node3D).global_position.distance_to(at) < r:
			(u as Unit).take_damage(1.0e12)

## Площадка: квадрат ±12 м проходим и сух, в поле карты
func _free_spot(base: Vector3) -> Vector3:
	for ring in range(0, 8):
		for ix in range(-ring, ring + 1):
			for iz in range(-ring, ring + 1):
				if maxi(absi(ix), absi(iz)) != ring:
					continue
				var c := base + Vector3(float(ix) * 10.0, 0.0, float(iz) * 10.0)
				var ok: bool = absf(c.x) < main.MAP_HALF_X - 30.0 and absf(c.z) < main.MAP_HALF_Z - 30.0
				for gx in range(-6, 7):
					for gz in range(-6, 7):
						var x: float = c.x + float(gx) * 2.0
						var z: float = c.z + float(gz) * 2.0
						if not GameManager.is_passable(x, z) or GameManager.is_water(x, z):
							ok = false
							break
					if not ok:
						break
				if ok:
					return c
	return base

func _file_ok(f: String) -> bool:
	return ResourceLoader.exists(AudioManager.sfx_path(f))

func _bank_ok(cat: String) -> bool:
	var arr: Variant = AudioManager.SFX_BANK.get(cat)
	if arr == null or (arr as Array).is_empty():
		return false
	for f in (arr as Array):
		if not _file_ok(String(f)):
			return false
	return true

func _db(cat: String) -> float:
	return float((AudioManager.SFX_LIMITS[cat] as Dictionary)["db"])

func _win(key: int, slot: int) -> bool:
	return AudioManager._squad_voice_last.has(key * AudioManager.VOICE_SLOTS + slot if slot != 0 else key)

func _run() -> void:
	seed(1113)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await pframes(30)
	for n in ["enemy_ai", "goblin_ai", "assault_event", "gnoll_ai", "cav_commander"]:
		var nd = main.get(n)
		if nd != null:
			nd.set_process(false)
			nd.set_physics_process(false)
	_Opt.squad_probes = false
	if "a" in _only: _a_banks()
	if "b" in _only: _b_slots()
	if "c" in _only: await _c_hooks()
	if "d" in _only: await _d_clash()
	if "e" in _only: await _e_shields()
	if "f" in _only: _f_boss()
	if "g" in _only: _g_door()
	if "h" in _only: await _h_mine()
	_finish()

# ─────────────────────────────────────────────────────────────────────────────
func _a_banks() -> void:
	print("\n═════ A. БАНКИ ═════")
	var ma: Array = AudioManager.SFX_BANK["melee_angry"]
	var pa: Array = AudioManager.SFX_BANK["push_angry"]
	verdict("A1 рык схватки — angry1, пуш — angry2-4 вперемешку",
		ma == ["angry1.wav"] and pa.size() == 3 and not ("angry1.wav" in pa)
		and _bank_ok("melee_angry") and _bank_ok("push_angry")
		and bool((AudioManager.SFX_LIMITS["push_angry"] as Dictionary).get("shuffle", false)),
		"схватка %s, пуш %s" % [str(ma), str(pa)])
	var want: float = _db("knight_roar") + 20.0 * log(0.7) / log(10.0)
	verdict("A2 пуш на 30 %% тише рыка ярости (%.1f дБ)" % want, absf(_db("push_angry") - want) < 0.1,
		"пуш %.1f дБ" % _db("push_angry"))
	verdict("A3 рык схватки — один голос на карту и окно ≥ 5 с, шанс на удар ≤ 5 %",
		int((AudioManager.SFX_LIMITS["melee_angry"] as Dictionary)["voices"]) == 1
		and float((AudioManager.SFX_LIMITS["melee_angry"] as Dictionary)["gap"]) >= 5.0
		and AudioManager.MELEE_ANGRY_CHANCE <= 0.05)
	verdict("A4 нарезка речи на месте: «Attack!» ×4, «Shields up!» ×3",
		(AudioManager.SFX_BANK["speech_attack"] as Array).size() == 4 and _bank_ok("speech_attack")
		and (AudioManager.SFX_BANK["shields_up"] as Array).size() == 3 and _bank_ok("shields_up"))
	verdict("A5 рыки босса — три файла (первые рыки пака)", (AudioManager.SFX_BANK["boss_grunt"] as Array).size() == 3
		and _bank_ok("boss_grunt"))
	var sa: Dictionary = AudioManager.SFX_LIMITS["sword_attack"]
	verdict("A6 замах мечей громче прежних −8 дБ, не громче попадания, голосов ≥ 10",
		float(sa["db"]) > -8.0 and float(sa["db"]) <= _db("sword_hit") and int(sa["voices"]) >= 10
		and (AudioManager.SFX_BANK["sword_attack"] as Array).size() == 3 and _bank_ok("sword_attack"),
		"замах %.1f, попадание %.1f, голосов %d" % [float(sa["db"]), _db("sword_hit"), int(sa["voices"])])
	verdict("A7 «Door Close» в банке интерфейса (build_door)",
		AudioManager.ui_path(String(AudioManager.UI_BANK["build_door"])).get_file() == "Door Close 1.wav"
		and ResourceLoader.exists(AudioManager.ui_path(String(AudioManager.UI_BANK["build_door"]))))

# ─────────────────────────────────────────────────────────────────────────────
func _b_slots() -> void:
	print("\n═════ B. ОКНА ПО СЛОТАМ ═════")
	var key := 777001
	var at := Vector3(0, 0, 0)
	var a0: bool = AudioManager.squad_voice("knight_angry", key, at, 0.0, 10.0)
	var b0: bool = _win(key, 0)
	AudioManager.squad_voice("push_angry", key, at, 0.0, 10.0, AudioManager.SLOT_PUSH)
	var b1: bool = _win(key, AudioManager.SLOT_PUSH)
	var calls: int = AudioManager.squad_voice_calls
	AudioManager.squad_voice("push_angry", key, at, 0.0, 10.0, AudioManager.SLOT_PUSH)
	var blocked: bool = AudioManager.squad_voice_calls == calls
	verdict("B1 окно слота пуша открывается при занятом общем окне отряда и держит повтор",
		not a0 and b0 and b1 and blocked, "общее %s, пуш %s, повтор глушится %s" % [str(b0), str(b1), str(blocked)])

# ─────────────────────────────────────────────────────────────────────────────
func _c_hooks() -> void:
	print("\n═════ C. РЫК СХВАТКИ И ПУШ ═════")
	var at: Vector3 = _free_spot(main.PLAYER_BASE_ANCHOR + Vector3(40.0, 0.0, 30.0))
	_wipe(at, 20.0)
	var sp := _unit("spearman", F, at)
	var wr := _unit("warrior", R, at + Vector3(2, 0, 0))
	var ar := _unit("archer", F, at + Vector3(4, 0, 0))
	var gs := _unit("goblin_spearman", GOB, at + Vector3(6, 0, 0))
	var sw := _unit("swordsman", F, at + Vector3(8, 0, 0))
	await pframes(2)
	# РАЗВОРОТ (письмо 15.11.2026, п. 1): рычание — только рыцари (warrior) и
	# двуручники (swordsman); копейщик молчит. Без ручки roar_knights_only —
	# прежнее правило 13.11 (копейщик рычит)
	var knights: bool = wr._melee_voice_ok() and sw._melee_voice_ok()
	var spear_on: bool = sp._melee_voice_ok()
	_Opt.roar_knights_only = false
	var spear_off: bool = sp._melee_voice_ok()
	_Opt.roar_knights_only = true
	verdict("C1 рык схватки — рыцарь и двуручник людей; копейщик, лучник, гоблин молчат (без ручки копейщик рычит)",
		knights and not spear_on and spear_off and not ar._melee_voice_ok() and not gs._melee_voice_ok(),
		"рыцари %s, копейщик %s/без ручки %s" % [str(knights), str(spear_on), str(spear_off)])
	AudioManager._squad_voice_last.clear()
	_Opt.melee_angry_voice = false
	var c0: int = AudioManager.squad_voice_calls
	wr._grunt_attack()
	var off_calls: int = AudioManager.squad_voice_calls - c0
	_Opt.melee_angry_voice = true
	c0 = AudioManager.squad_voice_calls
	wr._grunt_attack()
	var on_calls: int = AudioManager.squad_voice_calls - c0
	c0 = AudioManager.squad_voice_calls
	sp._grunt_attack()
	var sp_calls: int = AudioManager.squad_voice_calls - c0
	verdict("C2 удар рыцаря открывает окно рыка, копейщика — нет, ручка melee_angry_voice выключает",
		on_calls == 1 and off_calls == 0 and sp_calls == 0 and _win(wr._voice_key(), AudioManager.SLOT_MELEE_ANGRY),
		"рыцарь с ручкой %d, без %d, копейщик %d" % [on_calls, off_calls, sp_calls])
	AudioManager._squad_voice_last.clear()
	gs._push_voice(sp)          # гоблин толкает копейщика — молчат оба
	var k_sp: bool = _win(sp._voice_key(), AudioManager.SLOT_PUSH)
	var k_gs: bool = _win(gs._voice_key(), AudioManager.SLOT_PUSH)
	AudioManager._squad_voice_last.clear()
	gs._push_voice(wr)          # гоблин толкает рыцаря — кричит рыцарь
	var k_wr_in: bool = _win(wr._voice_key(), AudioManager.SLOT_PUSH)
	AudioManager._squad_voice_last.clear()
	wr._push_voice(gs)          # рыцарь толкает гоблина — кричит рыцарь
	var k_wr: bool = _win(wr._voice_key(), AudioManager.SLOT_PUSH)
	AudioManager._squad_voice_last.clear()
	sw._push_voice(gs)
	var k_sw: bool = _win(sw._voice_key(), AudioManager.SLOT_PUSH)
	verdict("C3 пуш кричит только рыцарь/двуручник — толкающий или толкаемый; копейщик и гоблин молчат",
		not k_sp and not k_gs and k_wr and k_wr_in and k_sw,
		"копейщик %s, гоблин %s, рыцарь %s/%s, двуручник %s" % [str(k_sp), str(k_gs), str(k_wr), str(k_wr_in), str(k_sw)])
	# Реже в 2-3 раза (письмо 15.11.2026): жребий × ROAR_RARE_KEEP
	var on_c: float = AudioManager.roar_chance(1.0)
	_Opt.roar_rare = false
	var off_c: float = AudioManager.roar_chance(1.0)
	_Opt.roar_rare = true
	verdict("C4 рычание в 2-3 раза реже: доля жребия в [1/3, 1/2], без ручки roar_rare — прежняя",
		on_c >= 1.0 / 3.0 - 1e-6 and on_c <= 0.5 + 1e-6 and is_equal_approx(off_c, 1.0)
		and is_equal_approx(AudioManager.roar_chance(AudioManager.PUSH_HIT_CHANCE), AudioManager.PUSH_HIT_CHANCE * on_c),
		"доля %.2f, без ручки %.2f" % [on_c, off_c])
	for u in [sp, wr, ar, gs, sw]:
		(u as Unit).take_damage(1.0e12)
	await pframes(2)

# ─────────────────────────────────────────────────────────────────────────────
## Пара отрядов лицом к лицу в 4 м: ждём первого контакта (свойство, потолок
## в физкадрах)
func _clash_pair(at: Vector3) -> Array:
	_wipe(at, 25.0)
	var a: int = _squad("warrior", F, at + Vector3(0, 0, -2.5), 12)
	var b: int = _squad("warrior", R, at + Vector3(0, 0, 2.5), 12)
	await pframes(4)
	GameManager.squad_attack_squad(a, b, true)
	GameManager.squad_attack_squad(b, a, true)
	return [a, b]

func _d_clash() -> void:
	print("\n═════ D. СТОЛКНОВЕНИЕ ═════")
	var fx: Node = GameManager.ground_fx()
	var at: Vector3 = _free_spot(main.PLAYER_BASE_ANCHOR + Vector3(-40.0, 0.0, 40.0))
	if main._camera != null:
		main._camera.jump_to(at)
	await pframes(10)
	AudioManager._squad_voice_last.clear()
	var on0: int = GameManager.clash_onsets
	var bu0: int = int(fx.get("clash_bursts"))
	var pair: Array = await _clash_pair(at)
	var t := 0
	while t < 600 and GameManager.clash_onsets == on0:
		await pframes(1)
		t += 1
	await pframes(4)
	var onsets: int = GameManager.clash_onsets - on0
	var bursts: int = int(fx.get("clash_bursts")) - bu0
	verdict("D1 контакт двух отрядов мечников — столкновение замечено (≤ 600 физкадров)",
		onsets >= 1, "столкновений %d за %d физкадров" % [onsets, t])
	verdict("D2 в зоне контакта поднят сгусток пыли",
		bursts >= 1 or not bool(load("res://scripts/game_settings.gd").dust_fx()),
		"сгустков %d, пыль включена %s" % [bursts, str(load("res://scripts/game_settings.gd").dust_fx())])
	var spk: bool = _win(int(pair[0]), AudioManager.SLOT_SPEECH) or _win(int(pair[1]), AudioManager.SLOT_SPEECH)
	# РАЗВОРОТ (письмо 15.11.2026, п. 2): «Attack!» — только на приказ атаки
	# игрока ПКМ (AudioManager.speech_attack_order из cav_attack_order, его
	# зовёт SelectionManager), в миг столкновения речь молчит
	verdict("D3 при speech_attack_order столкновение «Attack!» не открывает", spk != _Opt.speech_attack_order,
		"окно речи %s, ручка %s" % [str(spk), str(_Opt.speech_attack_order)])
	AudioManager._squad_voice_last.clear()
	var sp_sq: int = _squad("spearman", F, at + Vector3(12, 0, 0), 6)
	var sw_sq: int = _squad("swordsman", F, at + Vector3(-12, 0, 0), 6)
	await pframes(2)
	AudioManager.cav_attack_order([int(pair[1]), sp_sq, int(pair[0])])
	var o_red: bool = _win(int(pair[1]), AudioManager.SLOT_SPEECH)
	var o_sp: bool = _win(sp_sq, AudioManager.SLOT_SPEECH)
	var o_wr: bool = _win(int(pair[0]), AudioManager.SLOT_SPEECH)
	AudioManager._squad_voice_last.clear()
	AudioManager.cav_attack_order([sw_sq, int(pair[0])])
	var o_sw: bool = _win(sw_sq, AudioManager.SLOT_SPEECH)
	var o_one: bool = not _win(int(pair[0]), AudioManager.SLOT_SPEECH)
	var lim: Dictionary = AudioManager.SFX_LIMITS["speech_attack_order"]
	var pr: Array = lim["pitch"]
	verdict("D3б приказ ПКМ: «Attack!» у рыцарей/двуручников игрока, один клич на приказ; копейщики и красные молчат",
		o_wr and o_sw and o_one and not o_red and not o_sp,
		"рыцари %s, двуручники %s, один %s, красные %s, копейщики %s" % [str(o_wr), str(o_sw), str(o_one), str(o_red), str(o_sp)])
	verdict("D3в «Attack!» на приказ резче и громче: pitch ≥ 1.15, на 3-5 дБ громче речи столкновения, срез тишины",
		float(pr[0]) >= 1.15 and float(pr[1]) <= 1.25
		and _db("speech_attack_order") - _db("speech_attack") >= 3.0 and _db("speech_attack_order") - _db("speech_attack") <= 5.0
		and float(lim.get("from", 0.0)) > 0.0 and float(lim.get("from", 0.0)) < 0.07 and _bank_ok("speech_attack_order"),
		"pitch %s, %.1f дБ против %.1f" % [str(pr), _db("speech_attack_order"), _db("speech_attack")])
	_kill([sp_sq, sw_sq])
	# Повторного столкновения в той же рубке нет (CLASH_REARM_MS)
	var on1: int = GameManager.clash_onsets
	await pframes(120)
	var again: int = GameManager.clash_onsets - on1
	verdict("D4 идущая рубка — не новое столкновение каждый такт", again <= 1, "новых %d за 2 с" % again)
	_kill(pair)
	await pframes(30)
	# Ручки выключены — столкновения нет
	_Opt.clash_fx = false
	_Opt.speech_voice = false
	AudioManager._squad_voice_last.clear()
	var on2: int = GameManager.clash_onsets
	var bu2: int = int(fx.get("clash_bursts"))
	var pair2: Array = await _clash_pair(at + Vector3(0, 0, 0))
	await pframes(300)
	var hit_any: bool = false
	for s in pair2:
		for u in _members(int(s)):
			if (u as Unit)._enemy_contact or (u as Unit).attack_target != null:
				hit_any = true
	verdict("D5 без ручек clash_fx/speech_voice — ни пыли столкновения, ни речи",
		GameManager.clash_onsets == on2 and int(fx.get("clash_bursts")) == bu2
		and not _win(int(pair2[0]), AudioManager.SLOT_SPEECH) and hit_any,
		"столкновений %d, сгустков %d, бой шёл %s" % [GameManager.clash_onsets - on2,
			int(fx.get("clash_bursts")) - bu2, str(hit_any)])
	_Opt.clash_fx = true
	_Opt.speech_voice = true
	_kill(pair2)
	await pframes(30)

# ─────────────────────────────────────────────────────────────────────────────
func _e_shields() -> void:
	print("\n═════ E. ЩИТЫ ═════")
	var at: Vector3 = _free_spot(main.PLAYER_BASE_ANCHOR + Vector3(40.0, 0.0, -40.0))
	_wipe(at, 20.0)
	var w: int = _squad("warrior", F, at, 12)
	var s: int = _squad("spearman", F, at + Vector3(8, 0, 0), 12)
	await pframes(6)
	AudioManager._squad_voice_last.clear()
	GameManager.on_squad_stance(w, "defense")
	GameManager.on_squad_stance(s, "defense")
	var ww: bool = _win(w, AudioManager.SLOT_SPEECH)
	var ws: bool = _win(s, AudioManager.SLOT_SPEECH)
	AudioManager._squad_voice_last.clear()
	GameManager.on_squad_stance(w, "aggressive")
	var wa: bool = _win(w, AudioManager.SLOT_SPEECH)
	verdict("E1 «Shields up!» — мечники встают в «Защиту»; не копейщики и не выход из неё",
		ww and not ws and not wa, "мечники %s, копейщики %s, выход %s" % [str(ww), str(ws), str(wa)])
	_kill([w, s])
	await pframes(10)

# ─────────────────────────────────────────────────────────────────────────────
func _f_boss() -> void:
	print("\n═════ F. СВИНОБОСС ═════")
	var b: Unit = Building.PRELOAD_SCENES["pig_boss"].instantiate()
	var k: float = _GobCfg.BOSS_GROWL_RATE_MULT
	verdict("F1 рык босса вне ярости — boss_grunt (удар и клич)",
		b._sfx_grunt() == "boss_grunt" and b._sfx_shout() == "boss_grunt")
	verdict("F2 частота рыков ×1.2: шанс клича ×%.1f" % k,
		absf(k - 1.2) < 1e-6 and absf(b._shout_chance() - Unit.SHOUT_CHANCE * k) < 1e-6,
		"клич %.4f" % b._shout_chance())
	b.free()

# ─────────────────────────────────────────────────────────────────────────────
func _g_door() -> void:
	print("\n═════ G. ДВЕРЬ ═════")
	AudioManager.ui_last = ""
	AudioManager.worker_build_ack()
	verdict("G1 приказ рабочим по зданию — «Door Close»", AudioManager.ui_last == "build_door",
		"последнее событие %s" % AudioManager.ui_last)

## H. Сломанный рудник — не цель (ТЗ 13.11.2026, «хоровод у руин»)
func _h_mine() -> void:
	print("\n═════ H. СЛОМАННЫЙ РУДНИК ═════")
	var mine: Mine = null
	for grp in ["neutral_buildings", "player_buildings", "goblin_buildings", "enemy_buildings"]:
		for b in get_tree().get_nodes_in_group(grp):
			if b is Mine and not (b as Mine).broken and not (b as Building).is_dead():
				mine = b
				break
		if mine != null:
			break
	if mine == null:
		verdict("H0 рудник на карте есть", false)
		return
	mine._capture(Constants.FACTION_PLAYER)
	var mp: Vector3 = mine.global_position
	for u in GameManager._live_units.duplicate():
		if is_instance_valid(u) and not (u as Unit).is_dead() \
				and (u as Node3D).global_position.distance_to(mp) < 40.0:
			(u as Unit).take_damage(1.0e12)
	await pframes(5)
	var sid: int = _squad("warrior", Constants.FACTION_ENEMY, mp + Vector3(9, 0, 0), 12)
	for u in _members(sid):
		(u as Unit).command_attack(mine, true, true)
	var t0: int = Engine.get_physics_frames()
	while Engine.get_physics_frames() - t0 < 600:
		await get_tree().physics_frame
		if mine.broken:
			break
		if Engine.get_physics_frames() - t0 > 240:
			mine.take_damage(1.0e9)
	verdict("H1 рудник сломан и цел как узел", mine.broken and is_instance_valid(mine),
		"broken=%s" % mine.broken)
	await pframes(180)
	var on_mine := 0
	for u in _members(sid):
		var uu := u as Unit
		if uu.attack_target == mine or (uu._atk_pending and uu._atk_pending_target == mine):
			on_mine += 1
	verdict("H2 через 3 с никто не бьёт и не держит приказ на сломанный рудник", on_mine == 0,
		"на руднике %d из %d" % [on_mine, _members(sid).size()])
	var probe := _members(sid)[0] as Unit if not _members(sid).is_empty() else null
	if probe != null:
		probe.set_attack_target(mine)
	verdict("H3 сломанный рудник целью не берётся", probe != null and probe.attack_target != mine)
	var ai = main.get("enemy_ai")
	if ai != null:
		verdict("H4 красный ИИ не числит сломанный рудник целью захвата",
			not (mine in ai._foreign_mines()) and mine.target_gone())
	_kill([sid])
