extends Building
class_name Mine

## ═══════════════════════════════════════════════════════════════════════════
## ЗОЛОТОЙ РУДНИК: ЗАХВАТ ПЕХОТОЙ, РАБОЧИЕ ВНУТРИ, ФЛАГ ВЛАДЕЛЬЦА (10.09.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Три состояния — три картинки из assets/environment/resources/Gold_mine:
##   Inactive  — пустой: ничей или без рабочих внутри;
##   Active    — светится: внутри рабочие владельца;
##   Destroyed — руина (spawn_ruin); её восстанавливает рабочий кликом, руина
##               рудника ОБЩАЯ — отстроить может любая сторона, и рудник
##               достаётся тому, кто отстроил (meta ruin_any_faction).
## ЗАХВАТ: пехота ОДНОЙ стороны в CAPTURE_RADIUS без чужих бойцов CAPTURE_SEC
## подряд — рудник переходит к ней, над ним встаёт флажок цвета стороны
## (вымпел без лычек, BannerArt.faction_flag_texture). Пока рядом чужие
## защитники (в том числе гоблины и тролли) — не захватить. Рабочие в захват
## не идут (они добывают, а не воюют), гарнизон внутри тоже.
## ДОХОД: владельцу INCOME_BASE золота в секунду плюс INCOME_PER_WORKER за
## каждого рабочего внутри (не больше WORKER_CAP). Ничейный не платит никому.
## РАБОЧИЙ ЗАХОДИТ ВНУТРЬ тем же путём, что на стройку (ПКМ по руднику →
## Worker.command_build: work_position/add_builder — утиный контракт
## ConstructionSite), внутри скрыт как гарнизон замка (absorb), выходит ПКМ
## по руднику пустым выделением (release_all) или при гибели рудника.
## СМЕНА ВЛАДЕЛЬЦА НЕ ВЫГОНЯЕТ РАБОЧИХ — они переходят новому хозяину:
## сторона, строка ядра, отряд и ленты цветовой папки перекрашиваются
## (_recolor_worker).
## Фракция NEUTRAL (Constants.FACTION_NEUTRAL) — своя группа зданий, в
## «чужие» она никому не входит: ИИ и орда её не штурмуют, условие победы её
## не считает.

const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _Opt := preload("res://scripts/perf_config.gd")
const _BannerArtM := preload("res://scripts/BannerArt.gd")
const _SquadBannerM := preload("res://scripts/SquadBanner.gd")
const _GSM := preload("res://scripts/game_settings.gd")

const ART_DIR := "res://assets/environment/resources/Gold_mine/"
const SPRITE_INACTIVE  := ART_DIR + "GoldMine_Inactive.png"
const SPRITE_ACTIVE    := ART_DIR + "GoldMine_Active.png"
const SPRITE_DESTROYED := ART_DIR + "GoldMine_Destroyed.png"

## Радиус захвата вокруг рудника, м, и сколько секунд подряд пехота одной
## стороны должна стоять в нём без чужих
const CAPTURE_RADIUS := 8.0
const CAPTURE_SEC := 3.0
const CAPTURE_TICK := 0.25
## Доход владельцу: золота в секунду за сам рудник и за каждого рабочего
const INCOME_BASE := 10.0
const INCOME_PER_WORKER := 1.0
const WORKER_CAP := 5
## Флажок владельца: смещение от центра рудника (по земле) и высота древка
const FLAG_OFFSET := Vector3(-1.7, 0.0, 0.8)
const FLAG_Y := 1.55

signal captured(new_faction)
## ── ТРЕВОГА (спринт 17) ────────────────────────────────────────────────────
## Рудник бьют или начали захватывать чужие — владельцу (орде) пора собираться.
## Сигнал один на оба события, кто и откуда — в аргументах
signal attacked(by_faction, at)
## Стенды: сколько раз рудник поднимал тревогу
var alarms: int = 0

## Рабочие внутри (скрыты, как гарнизон)
var workers: Array = []
## Счётчики для стендов
var captures: int = 0
var income_total: float = 0.0

var _capture_by: int = -1
var _capture_t: float = 0.0
var _tick_t: float = 0.0
var _income_acc: float = 0.0
var _flag: MeshInstance3D = null
var _state_sprite: String = ""
var _base_name: String = "Золотой рудник"

func _ready() -> void:
	building_id  = "mine"
	sprite_path  = SPRITE_INACTIVE
	max_health   = _UCfg.building_stat("mine", "max_hp", 250.0)
	build_size   = _UCfg.building_size("mine", Vector3(3.0, 2.0, 3.0))
	_base_name   = String(_UCfg.building_cfg("mine").get("name", "Золотой рудник"))
	_configure_kind()
	display_name = _base_name
	is_dropoff   = false
	super._ready()
	_refresh_flag()
	_refresh_sprite()
	_refresh_name()
	set_process(true)

## Крючок наследника (цитадель крепости, scripts/fort/Citadel.gd): свой id,
## рисунок и габарит — до сборки вида
func _configure_kind() -> void:
	pass

## Радиус и срок захвата: у цитадели свои
func capture_radius() -> float:
	return CAPTURE_RADIUS

func capture_sec() -> float:
	return CAPTURE_SEC

## Картинка заменяет процедурный вид целиком: здесь только форма клика и маркер
func _build_visual() -> void:
	_add_pick_shape()
	selection_ring = make_selection_marker()
	add_child(selection_ring)

func is_neutral() -> bool:
	return faction == Constants.FACTION_NEUTRAL

func is_active() -> bool:
	return not workers.is_empty()

func has_room() -> bool:
	return workers.size() < WORKER_CAP

func income_per_sec() -> float:
	if is_neutral() or broken:
		return 0.0
	# Улучшение склада «Золото» растит и выработку рабочих рудника (ТЗ 04.11.2026).
	# ТЗ 05.11.2026, п. 2: та же модель, что у сдачи на склад — выработка рабочих
	# базовая, множитель эффективности склада — к сданному (Worker.eco_deposit_mult);
	# пассивный INCOME_BASE владельца складом не множится
	var k: float = 1.0
	if _Opt.eco_carry:
		k = Worker.eco_deposit_mult(faction, Constants.RESOURCE_GOLD) if _Opt.eco_deposit \
			else 1.0 + GameManager.eco_bonus(faction, "gold")
	return INCOME_BASE + INCOME_PER_WORKER * float(workers.size()) * k

func _needs_tick() -> bool:
	return true

## Часы подсистемы для телеметрии партии (perf_config.sys_meter, аудит 17.11.2026):
## выключено — одна проверка bool; тело такта — _process_body
const _OptSys := preload("res://scripts/perf_config.gd")
func _process(delta: float) -> void:
	if not _OptSys.sys_meter:
		_process_body(delta)
		return
	var _sys_t: int = Time.get_ticks_usec()
	_process_body(delta)
	_OptSys.sys_add("mine", Time.get_ticks_usec() - _sys_t)

func _process_body(delta: float) -> void:
	super._process(delta)
	if _dead:
		return
	_tick_t += delta
	if _tick_t >= CAPTURE_TICK:
		# Сломанный рудник не захватывается: сначала ремонт
		if not broken:
			_tick_capture(_tick_t)
		_tick_t = 0.0
	# Доход капает и орде (спринт 17): «условно золото капает гоблинам» —
	# в банк третьей стороны, игроку он не показывается
	if Constants.is_human_side(faction) \
			or faction == Constants.FACTION_GOBLIN:
		_income_acc += delta * income_per_sec()
		if _income_acc >= 1.0:
			var whole: float = floor(_income_acc)
			_income_acc -= whole
			income_total += whole
			ResourceManager.gather_resource(faction, Constants.RESOURCE_GOLD, whole)

## ── ЗАХВАТ ─────────────────────────────────────────────────────────────────
## Кто стоит рядом: пехота сторон-претендентов (игрок, ИИ) считается, рабочие
## и гарнизон — нет; гоблины и тролли захватывать не умеют, но ЗАЩИЩАЮТ —
## при них захват невозможен
func _tick_capture(dt: float) -> void:
	var present: Dictionary = {}
	var contested := false
	for n in GameManager.unit_grid.query_radius(global_position, capture_radius()):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		if u is Worker:
			continue
		var f: int = int(u.faction)
		# ── ОРДА ЗАХВАТЫВАЕТ НАРАВНЕ С ЛЮДЬМИ (спринт 17) ─────────────────
		# Прежде гоблины только «защищали»: при них захват стоял. Теперь
		# рудник — цель всех трёх сторон; тролли по-прежнему лишь мешают
		if Constants.is_human_side(f) \
				or (f == Constants.FACTION_GOBLIN and u.stat_id != "troll"):
			present[f] = int(present.get(f, 0)) + 1
		else:
			contested = true
	# ── ТРЕВОГА РУДНИКА ОРДЫ (спринт 17) ───────────────────────────────────
	# Чужой боец на площадке — владельцу пора собираться, даже если охрана
	# рядом и захват не идёт. Не чаще раза в ALARM_GAP_SEC: сигнал только
	# продлевает тревогу вожака, а счётчик стендов иначе считал бы такты
	if faction == Constants.FACTION_GOBLIN:
		for pf in present:
			if int(pf) != faction:
				# Под перемирием игрок на площадке (подход, захват) — не удар:
				# тревога только от урона (01.12.2026 вечер, truce_horde_calm)
				if int(pf) == Constants.FACTION_PLAYER and GameManager.truce_horde_calm():
					continue
				_raise_alarm(int(pf))
				break
	if contested or present.size() != 1:
		_capture_by = -1
		_capture_t = 0.0
		return
	var f2: int = int(present.keys()[0])
	# Союзник не перехватывает рудник, в котором сидят рабочие хозяина (ТЗ
	# 16.12.2026, п. 8): занять можно только пустой — хозяин вывел артель
	if f2 == faction or (_Opt.ally_mine_respect and not workers.is_empty()
			and Constants.allied(f2, faction)):
		_capture_by = -1
		_capture_t = 0.0
		return
	if _capture_by != f2:
		_capture_by = f2
		_capture_t = 0.0
	_capture_t += dt
	if _capture_t >= capture_sec():
		_capture(f2)

## Доля захвата (стенды и интерфейс): 0 — никто не захватывает
func capture_progress() -> float:
	if _capture_by < 0:
		return 0.0
	return clampf(_capture_t / capture_sec(), 0.0, 1.0)

func capturing_faction() -> int:
	return _capture_by

func _capture(f: int) -> void:
	var old: int = faction
	remove_from_group(Constants.building_group(old))
	faction = f
	add_to_group(Constants.building_group(f))
	# Свой рудник виден всегда: обход тумана чужие/ничейные постройки прячет
	# и показывает, а player_buildings не трогает (ТЗ-C 19.09.2026)
	if f == Constants.FACTION_PLAYER:
		set_fog_hidden(false)
	_capture_by = -1
	_capture_t = 0.0
	captures += 1
	for w in workers:
		if w != null and is_instance_valid(w):
			_recolor_worker(w as Unit, f)
	_refresh_flag()
	_refresh_sprite()
	_refresh_name()
	if f != Constants.FACTION_PLAYER and _rally_visible:
		set_selected(false)
	# ── ЗАХВАЧЕН — БИТЬ ЕГО БОЛЬШЕ НЕКОМУ (ТЗ 21.11.2026, п. 7) ──────────────
	# Новый хозяин продолжал рубить свой же рудник: цель и замок атакующих
	# снимаются, отряд встаёт на месте
	if _Opt.mine_capture_no_hit:
		for n in GameManager.unit_grid.query_radius(global_position, 30.0):
			if n == null or not is_instance_valid(n):
				continue
			var u := n as Unit
			if u == null or u.is_dead() or int(u.faction) != f:
				continue
			if u.attack_target == self or u._atk_pending_target == self:
				if u.target_lock:
					u.release_target_lock("mine_captured")
				u._atk_pending = false
				u._atk_pending_target = null
				u.set_attack_target(null)
	captured.emit(f)

## ── ФЛАЖОК ВЛАДЕЛЬЦА ───────────────────────────────────────────────────────
## Тот же узел, что у знамени отряда (ветровой материал, картинка BannerArt),
## только полотнище — цвет стороны, без лычек. Ставится ЛОКАЛЬНО: рудник
## получает свою точку уже после add_child, и глобальная установка отстала бы
func _refresh_flag() -> void:
	if is_neutral():
		if _flag != null and is_instance_valid(_flag):
			_flag.visible = false
		return
	var cloth: Color = _GSM.color_tint(GameManager.color_of(faction))
	var tex: Texture2D = _BannerArtM.faction_flag_texture(cloth)
	if _flag == null or not is_instance_valid(_flag):
		_flag = _SquadBannerM.create(1)
		_flag.name = "MineFlag"
		add_child(_flag)
	_flag.call("build_texture", tex)
	_flag.position = Vector3(FLAG_OFFSET.x + float(_SquadBannerM.POLE_OFFSET_X), FLAG_Y, FLAG_OFFSET.z)
	_flag.visible = true

func flag_visible() -> bool:
	return _flag != null and is_instance_valid(_flag) and _flag.visible

## ── КАРТИНКА ПО СОСТОЯНИЮ ──────────────────────────────────────────────────
func _refresh_sprite() -> void:
	var want: String = SPRITE_ACTIVE if is_active() else SPRITE_INACTIVE
	if broken and ResourceLoader.exists(SPRITE_DESTROYED):
		want = SPRITE_DESTROYED
	if want == _state_sprite:
		return
	var spr := get_node_or_null("BuildingSprite") as MeshInstance3D
	if spr == null:
		return
	var q := spr.mesh as QuadMesh
	if q == null:
		return
	var mat := q.material as ShaderMaterial
	if mat == null or not ResourceLoader.exists(want):
		return
	mat.set_shader_parameter("albedo_tex", load(want))
	_state_sprite = want

func state_sprite() -> String:
	return _state_sprite

func _refresh_name() -> void:
	if broken:
		display_name = "%s (разрушен — нужен ремонт)" % _base_name
	elif is_neutral():
		display_name = "%s (ничей)" % _base_name
	else:
		display_name = "%s — рабочих %d/%d" % [_base_name, workers.size(), WORKER_CAP]

## ── РАБОЧИЕ ВНУТРИ: УТИНЫЙ КОНТРАКТ СТРОЙКИ ────────────────────────────────
## Worker.command_build(рудник) ведёт рабочего к work_position и у стены зовёт
## add_builder — здесь это и есть вход внутрь
## У рудника мест артели нет: рабочий идёт ко входу (свой контракт)
func work_slot(w: Node3D) -> Vector3:
	return work_position(w.global_position)

func work_position(from: Vector3) -> Vector3:
	var d: Vector3 = from - global_position
	d.y = 0.0
	if d.length() < 0.01:
		d = Vector3.BACK
	d = d.normalized()
	return global_position + d * (edge_distance(d) + 0.6)

func edge_distance(_dir: Vector3) -> float:
	return maxf(build_size.x, build_size.z) * 0.5

func add_builder(w: Node) -> void:
	var u := w as Worker
	if u == null or not is_instance_valid(u) or u.garrisoned or _dead:
		return
	# Сломанный или раненый — сначала ремонт у стены (контракт Building), а
	# не вход внутрь: рабочий зовёт add_builder каждый такт, пока стоит у
	# стены, и на полном запасе тот же вызов заводит его внутрь сам (ТЗ
	# 03.11.2026, пятое письмо: «сначала чинят, потом садятся»)
	if needs_repair():
		super.add_builder(w)
		return
	# ── РАБОЧИЙ ЗАНИМАЕТ НИЧЕЙНЫЙ РУДНИК (ТЗ 09.12.2026, п. 3) ────────────────
	# Символический захват: дошёл до двери ничейного рудника, чужих бойцов на
	# площадке нет — рудник его стороны (флажок, картинка), и он входит первым
	if is_neutral() and _Opt.mine_worker_claim and Constants.is_human_side(int(u.faction)) \
			and not _claim_contested(int(u.faction)):
		worker_claims += 1
		_capture(int(u.faction))
	if int(u.faction) != faction or not has_room():
		# ── ЛИШНИЙ У ЦЕЛОГО РУДНИКА СВОБОДЕН (ТЗ 11.11.2026, пятое письмо) ──
		# Жалоба: «рудник достроен на 100 %, а рабочие бесконечно стоят у
		# стенки с молотком». Чинить приходят артелью больше WORKER_CAP;
		# починили — первые зашли внутрь, остальным места нет, а repair_done()
		# у целого рудника всегда false (иначе рабочего гнало бы прочь от
		# входа) — и они стояли в BUILDING вечно. Работы у стены больше нет:
		# задача снимается тем же путём, что «достроено» (очередь Shift жива)
		_repairers.erase(w)
		mine_full_releases += 1
		u.on_construction_finished()
		return
	_absorb(u)

## Стендам: сколько рабочих отпущено от целого рудника без места
static var mine_full_releases: int = 0
## Стендам: сколько ничейных рудников занято рабочими
static var worker_claims: int = 0

## Чужой (не этой стороны) живой боец на площадке захвата — занять нельзя
func _claim_contested(f: int) -> bool:
	for n in GameManager.unit_grid.query_radius(global_position, CAPTURE_RADIUS):
		if n == null or not is_instance_valid(n):
			continue
		var u := n as Unit
		if u == null or u.is_dead() or u.garrisoned or u is Worker:
			continue
		if int(u.faction) != f:
			return true
	return false

func remove_builder(w: Node) -> void:
	_repairers.erase(w)

## У рудника «работа кончилась» — только руина: базовый repair_done по
## полному запасу гнал бы рабочего прочь от целого рудника (ТЗ 19.09, ремонт)
func repair_done() -> bool:
	if broken:
		return false
	return _dead

func builder_count() -> int:
	return _repairers.size() if needs_repair() else workers.size()

## Вход: тот же приём, что Castle.absorb_unit — боец снят с карты целиком
## (слот отрисовки, кольцо, сетка, группы, строка ядра — off-map)
func _absorb(u: Unit) -> void:
	u.garrisoned = true
	u.end_retreat(true)
	u.visible = false
	u.leave_render()
	u.set_draw(false)
	u.set_tick(false)
	GameManager.forget_on_map(u)
	GameManager.unit_grid.remove(u)
	for g in Constants.UNIT_GROUPS.values():
		u.remove_from_group(String(g))
	u.state = Unit.State.IDLE
	u.global_position = global_position
	u.garrison_host = self
	u.set_off_map(true)
	if u is Worker:
		(u as Worker).build_target = null
	workers.append(u)
	_refresh_sprite()
	_refresh_name()

## Выпустить всех (ПКМ по руднику пустым выделением, гибель рудника)
func release_all() -> bool:
	if workers.is_empty():
		return false
	var list: Array = workers.duplicate()
	workers.clear()
	var k := 0
	for w in list:
		if w == null or not is_instance_valid(w):
			continue
		var ang: float = TAU * 0.381966 * float(k) + 0.7
		var r: float = edge_distance(Vector3.BACK) + 1.2 + 0.5 * sqrt(float(k))
		_release(w as Unit, global_position + Vector3(cos(ang) * r, 0.0, sin(ang) * r))
		k += 1
	_refresh_sprite()
	_refresh_name()
	return true

func _release(u: Unit, at: Vector3) -> void:
	if u == null or not is_instance_valid(u) or not u.garrisoned:
		return
	u.garrisoned = false
	u.garrison_host = null
	u.visible = true
	var spot: Vector3 = GameManager.land_target(Vector3(at.x, 0.0, at.z))
	u.global_position = Vector3(spot.x, GameManager.get_terrain_height(spot.x, spot.z), spot.z)
	u.add_to_group(Constants.unit_group(int(u.faction)))
	u.set_draw(true)
	u.set_tick(true)
	u.enter_render()
	u.set_off_map(false)
	if u.has_method("on_construction_finished"):
		u.call("on_construction_finished")

## Урон по укрытому внутри получает рудник (см. Unit.take_damage)
const ALARM_GAP_SEC := 2.0
var _alarm_at_ms: int = -100000

func _raise_alarm(by: int) -> void:
	var now: int = Unit.game_ms()
	if now - _alarm_at_ms < int(ALARM_GAP_SEC * 1000.0):
		return
	_alarm_at_ms = now
	alarms += 1
	attacked.emit(by, global_position)

## Удар по руднику орды — тревога владельцу (см. attacked)
func take_damage(amount: float, attacker: Node = null) -> void:
	if broken:
		return
	# Свои по своему руднику не бьют (ТЗ 21.11.2026, п. 7)
	if _Opt.mine_capture_no_hit and attacker != null and is_instance_valid(attacker):
		var sf: Variant = attacker.get("faction")
		if sf != null and int(sf) == faction:
			return
	if not _dead and faction == Constants.FACTION_GOBLIN and attacker != null \
			and is_instance_valid(attacker):
		var afv: Variant = attacker.get("faction")
		var af: int = int(afv) if afv != null else -1
		if af != faction:
			_alarm_at_ms = -100000
			_raise_alarm(af)
	super.take_damage(amount, attacker)

## Захват снаружи (стартовый рудник орды ставится уже захваченным)
func set_owner_faction(f: int) -> void:
	if f == faction:
		return
	_capture(f)

func absorb_damage_for(_u: Unit, amount: float, attacker: Node3D = null) -> void:
	take_damage(amount, attacker)

## Смена хозяина: рабочий переходит новой стороне — сторона, строка ядра,
## отряд-из-одного и ленты ЦВЕТОВОЙ ПАПКИ новой стороны
func _recolor_worker(u: Unit, f: int) -> void:
	u.faction = f
	if u._soa >= 0:
		GameManager.army.set_faction(u._soa, f)
	GameManager.remove_from_squad(u)
	var sid: int = GameManager.new_squad(f, "worker")
	GameManager.add_to_squad(sid, u)
	if u is Worker:
		var w := u as Worker
		if w._pawn_sprite != null and is_instance_valid(w._pawn_sprite):
			w._pawn_sprite.queue_free()
			w._pawn_sprite = null
		w._active_sprite = null
		w._setup_worker_visual()
		w._look_ok = false

## ── «ГИБЕЛЬ» РУДНИКА: ХОЗЯИН ТЕРЯЕТСЯ, РУДНИК ОСТАЁТСЯ (ТЗ 25.09.2026, п. 6) ──
## Рудник — ПОСТОЯННЫЙ ОБЪЕКТ КАРТЫ: он меняет владельца, но не исчезает.
## Прежде он умирал как обычное здание (Building._die: руина + queue_free),
## а руины с ТЗ 24.09 растворяются через RUIN_LIFETIME_SEC. Игроку рудник
## сам не восстанавливался, и через десять минут вместе с руиной с карты
## уходило и место рудника — «верхний рудник самопроизвольно пропал, на нём
## нельзя ничего построить». Теперь снос рудника = СБРОС ВЛАДЕЛЬЦА: рабочие
## выбегают, рудник становится НИЧЕЙНЫМ с полным запасом прочности, и
## вернуть его можно тем же захватом пехотой, что и любой ничейный.
## ИИ и орда, как и прежде (спринт 18), возвращают себе свой рудник через
## MINE_RESTORE_SEC, если никто не захватил его раньше, — теперь это тот же
## узел, а не новый рудник на месте руины. queue_free у рудника не зовётся
## НИГДЕ, и _dead у него не взводится никогда
const MINE_RESTORE_SEC := 60.0
const MINE_RESTORE_RETRY_SEC := 20.0
## Стендам: сколько раз рудник был «снесён» (сброшен в ничейный)
var razed: int = 0

func _die() -> void:
	if _dead or broken:
		return
	release_all()
	var f: int = faction
	razed += 1
	# ── САМОВОССТАНОВЛЕНИЯ НЕТ (ТЗ 03.11.2026, четвёртое письмо) ───────────
	# Снесённый рудник остаётся РАЗРУШЕННЫМ: ноль запаса, картинка руины, ни
	# дохода, ни захвата — пока рабочие не починят его до полного (ремонт
	# забирает рудник стороне ремонтников). Прежний сброс в ничейный с полным
	# запасом — под ручкой mine_breakable = false
	if _Opt.mine_breakable:
		broken = true
		current_health = 0.0
	else:
		current_health = max_health
	_update_hp_bar()
	# ── АТАКУЮЩИЕ ОТПУСКАЮТ РУДНИК (ТЗ 14.10.2026, п. 9) ──────────────────
	# Рудник не умирает, а сбрасывается в ничейный с полным запасом — и
	# сигнала гибели прежде не было: стрелки держали его целью вечно и
	# «зацикливались», осыпая ничейный рудник стрелами (каждый «снос» снова
	# сбрасывал запас). Подписчик died — только атакующий боец
	# (Unit._on_attack_target_died): он снимает цель и ищет живую
	died.emit(self)
	if f != Constants.FACTION_NEUTRAL:
		_capture(Constants.FACTION_NEUTRAL)
	_refresh_sprite()
	_refresh_name()
	if Constants.is_ai_side(f) or f == Constants.FACTION_GOBLIN:
		GameManager.mine_restore_pending += 1
		get_tree().create_timer(MINE_RESTORE_SEC).timeout.connect(_restore_owner.bind(f))

## Возврат ИИ/орде по таймеру: только если за это время рудник никто не взял
func _restore_owner(f: int) -> void:
	GameManager.mine_restore_pending = maxi(GameManager.mine_restore_pending - 1, 0)
	if not is_inside_tree() or not is_neutral():
		return
	# Свой рабочий отряд ИИ/орды чинит рудник за то же время (у ИИ нет
	# ветки ремонта; игроку рудник сам не чинится)
	if broken:
		# Рудник прямо сейчас чинит ЧУЖАЯ артель (ТЗ 11.11.2026, пятое письмо):
		# прежний хозяин не забирает его из-под молотков — он целым доставался
		# врагу, а наши рабочие оставались стоять у чужой стены. Повтор позже
		for w in _repairers:
			if w != null and is_instance_valid(w) and int((w as Unit).faction) != f \
					and not (w as Unit).is_dead():
				GameManager.mine_restore_pending += 1
				get_tree().create_timer(MINE_RESTORE_RETRY_SEC).timeout.connect(_restore_owner.bind(f))
				return
		_finish_repair(f)
		GameManager.mine_restores += 1
		return
	set_owner_faction(f)
	GameManager.mine_restores += 1

## ── РЕМОНТ СЛОМАННОГО (ТЗ 03.11.2026, четвёртое письмо) ────────────────
## Запас растёт тактом Building._tick_repair; на полном — рудник цел и
## переходит стороне ремонтников
var broken: bool = false

## Сломанный рудник — не цель (ТЗ 13.11.2026, «хоровод у руин»): урон он не
## принимает, died шлёт один раз, и атакующие били его без конца
func target_gone() -> bool:
	return _dead or broken
## Стендам: сколько раз рудник починили
var repairs_done: int = 0

func needs_repair() -> bool:
	return broken or (not _dead and current_health < max_health - 0.01)

func _tick_repair(delta: float) -> void:
	if not broken:
		# Раненый целый — обычный ремонт Building
		super._tick_repair(delta)
		return
	var who: int = -1
	for w in _repairers:
		if w != null and is_instance_valid(w):
			who = int((w as Unit).faction)
			break
	super._tick_repair(delta)
	if current_health >= max_health - 0.01 and who >= 0:
		_finish_repair(who)

func _finish_repair(f: int) -> void:
	broken = false
	current_health = max_health
	repairs_done += 1
	_repairers.clear()
	_update_hp_bar()
	if f != faction:
		_capture(f)
	_refresh_sprite()
	_refresh_name()

func ruin_sprite_override() -> String:
	return SPRITE_DESTROYED

func ruin_any_faction() -> bool:
	return true
