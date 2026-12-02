extends Node
class_name SquadCommander
const _SysM := preload("res://scripts/perf_config.gd")
## ═══════════════════════════════════════════════════════════════════════════
## КОМАНДЫ ОТРЯДУ: ДЕРЖАТЬ ПОЗИЦИЮ [S] · ВОЛЬНО [C] · АТАКА ПО ПУТИ [A]
## ═══════════════════════════════════════════════════════════════════════════
## ТЗ 23.09.2026. Три команды на выделение целиком: выделен один отряд —
## применяется к нему, выделено десять — ко всем десяти одновременно.
##
## ДВЕ ИЗ ТРЁХ КОМАНД УЖЕ БЫЛИ В ИГРЕ, И ЗАВОДИТЬ ИМ ВТОРУЮ МЕХАНИКУ НЕЛЬЗЯ.
## «Держать позицию» — это стойка ЗАЩИТА (STANCES.defense.holds_ground: боец
## с места не сходит, бьёт только то, до чего достаёт), «Вольно» — стойка
## АТАКА (свободное авто-агро). Заведи я под них третье состояние — в проекте
## стало бы два независимых источника правды о том, преследует боец врага или
## нет, и разошлись бы они на первой же правке. Поэтому S и C — ТОНКИЕ
## ОБЁРТКИ над set_selection_stance, а вся новая логика здесь — только третья
## команда, Attack-Move.
##
## ── ЧТО ТАКОЕ ATTACK-MOVE И ЧЕМ ОН ОТЛИЧАЕТСЯ ОТ ОБЫЧНОГО МАРША ───────────
## Обычный ПКМ: отряд идёт в точку и по дороге дерётся только с тем, кто сам
## на него полез (авто-агро от поста, AGGRO_RADIUS 5 м). Attack-Move: отряд
## идёт в точку, но САМ ищет противника в радиусе своего оружия, вступает в
## бой, а зачистив — возвращается к маршу в ТУ ЖЕ точку и встаёт там В ТОЙ ЖЕ
## формации, в какой вышел.
##
## ── ПОЧЕМУ СКАН ЖИВЁТ ЗДЕСЬ, А НЕ У БОЙЦА (требование ТЗ, п. 3) ───────────
## «Каждому юниту делать area_scan каждый кадр запрещено». В этом проекте так
## никто и не делает — но соблазн велик, и вот цена: отряд копейщиков это
## 60 моделей, пятнадцать отрядов — 900 сканов в кадр, 54 000 в секунду.
## Здесь скан ОДИН НА ОТРЯД и идёт от его центра (медианы), раз в AM_TICK_SEC,
## и даже эти редкие сканы разложены по кадрам очередью: за один период
## обслуживается вся очередь, но в каждом кадре — только её доля. Тем же
## приёмом считается мораль (GameManager._sweep_morale), и заведён он ровно
## по этой причине: два десятка отрядов в одном кадре давали видимый горб.
##
## ── ЦЕЛЬ РАЗДАЁТСЯ ОТРЯДУ, А НЕ БОЙЦУ ────────────────────────────────────
## Найдя врага, командир отдаёт ОДИН command_attack всем членам отряда — ту
## же самую цель. Разбор чужого строя по моделям делает Unit.command_attack
## через GameManager.squad_pick_member: отряд бьёт назначенный отряд сообща,
## но не сваливается всей толпой на одну модель. Это дословно то же правило,
## по которому работает ПКМ игрока (см. SelectionManager._handle_right_click),
## и другого правила у приказа атаки в проекте быть не должно.

const _UCfgSC := preload("res://scripts/unit_stats_config.gd")
const _OptSC := preload("res://scripts/perf_config.gd")
const _SqFormSC := preload("res://scripts/units/SquadFormation.gd")

## ═══════════════════════════════════════════════════════════════════════════
## АДАПТИВНЫЙ СКАН И ДЕСИНХРОНИЗАЦИЯ (ТЗ 10.10.2026, второе письмо)
## ═══════════════════════════════════════════════════════════════════════════
## Такт командира (AM_TICK_SEC) остаётся — он дешёвый: поводок, колонна,
## прибытие, «кто ударил» (запись в словаре, без сетки). ДОРОГОЙ шаг — скан
## к сетке соседей — идёт по СВОЕМУ расписанию отряда: бой ~0.9 с (скан нужен
## только чтобы выбрать новую цель отряду: бьют бойцы по своей перезарядке и
## сами перенацеливаются после гибели цели), марш ~1.75 с, покой ~3 с.
## Каждый интервал ×SCAN_JITTER (0.8-1.2), стартовая фаза отряда —
## случайная в пределах интервала: тридцать отрядов одного клика не сканируют
## одним кадром. Между сканами действует последний найденный враг (жив и
## рядом — бой продолжается); погиб он в бою — внеочередной скан, но не
## раньше SCAN_MIN_GAP_MS после прошлого. Ручка A/B — perf_config.am_adaptive
const SCAN_COMBAT_MS := 900
const SCAN_MARCH_MS := 1750
const SCAN_IDLE_MS := 3000
const SCAN_JITTER := 0.2
const SCAN_MIN_GAP_MS := 300
## ═══════════════════════════════════════════════════════════════════════════
## ОЧЕРЕДЬ ПРИКАЗОВ БОЙЦАМ (ТЗ 10.10.2026, «растянуть раздачу по кадрам»)
## ═══════════════════════════════════════════════════════════════════════════
## A/B адаптивного скана показал: пики кадра командира (17-27 мс) дают не
## сканы, а РАЗДАЧИ — марш заново всему отряду (60 command_move с постройкой
## дорог), подход к угрозе, атака отряда. Решение принимается сразу, а
## исполнение копится здесь и раздаётся с бюджетом ORDER_BUDGET_USEC на кадр
## (не меньше ORDER_MIN_PER_FRAME приказов, чтобы очередь не стояла на тяжёлом
## кадре). Боец в очереди один: новый приказ заменяет ещё не отданный.
## Отмена режима отряда (новый приказ игрока, прибытие) снимает его приказы.
## Ручка A/B — perf_config.am_order_queue
const ORDER_BUDGET_USEC := 1500
const ORDER_MIN_PER_FRAME := 1
const OQ_MOVE := 0
var am_move_n: int = 0
var _mv_tag: String = ""
const OQ_ATTACK := 1
var _oq_ids: Array = []             # порядок (instance_id), без повторов
var _oq: Dictionary = {}            # instance_id -> [unit, kind, sid, a, b, c]
var _oq_pending: Dictionary = {}    # sid -> сколько приказов ждёт
## Стендам: всего поставлено в очередь / роздано / снято отменой, худшая
## глубина очереди и худшее ожидание приказа (кадров)
var oq_queued: int = 0
var oq_issued: int = 0
var oq_dropped: int = 0
var oq_depth_max: int = 0
var oq_wait_max: int = 0
## Самый дорогой одиночный приказ и самый дорогой такт отряда (мкс)
var oq_issue_max_us: int = 0
var tick_max_us: int = 0

## Без качелей по тушам (am_foe_sticky): держим свою цель, если она не
## дальше новой на AM_FOE_KEEP_M; ту же цель тому же бойцу — не чаще
## AM_FOE_REGIVE_MS (id бойца → [id цели, game_ms])
const AM_FOE_KEEP_M := 4.0
const AM_FOE_REGIVE_MS := 2500
var _foe_given: Dictionary = {}
var foe_regive_skips: int = 0

func _enqueue(u: Unit, sid: int, kind: int, a, b, c) -> void:
	if _OptSC.cmd_other_stacks and kind == OQ_MOVE:
		am_move_n += 1
		if am_move_n % 7 == 0:
			_OptSC.stack_sample("AMMOVE:" + _mv_tag)
	elif _OptSC.cmd_other_stacks:
		am_move_n += 1
		if am_move_n % 7 == 0:
			_OptSC.stack_sample("AMATK:" + (String(a.get("stat_id")) if a is Unit else "bld"))
	if not _OptSC.am_order_queue:
		_issue(u, kind, a, b, c)
		return
	var id: int = u.get_instance_id()
	var had: Variant = _oq.get(id)
	if had == null:
		_oq_ids.append(id)
		_oq_pending[sid] = int(_oq_pending.get(sid, 0)) + 1
	elif int((had as Array)[2]) != sid:
		_oq_pending[int((had as Array)[2])] = maxi(int(_oq_pending.get(int((had as Array)[2]), 1)) - 1, 0)
		_oq_pending[sid] = int(_oq_pending.get(sid, 0)) + 1
	# Кадр постановки — для замера ожидания; у заменённого приказа он прежний
	var f0: int = int((had as Array)[6]) if had != null else Engine.get_physics_frames()
	_oq[id] = [u, kind, sid, a, b, c, f0]
	if Unit.dbg_order_src:
		var stk: Array = get_stack()
		var where: PackedStringArray = PackedStringArray()
		for k in range(1, mini(stk.size(), 4)):
			where.append("%s:%d" % [String((stk[k] as Dictionary).get("function", "?")), int((stk[k] as Dictionary).get("line", 0))])
		_dbg_enq[id] = "%s@%d" % ["<".join(where) if not where.is_empty() else "?", Engine.get_physics_frames()]
	oq_queued += 1
	oq_depth_max = maxi(oq_depth_max, _oq.size())

## Отладка стендов (Unit.dbg_order_src): кто поставил приказ в очередь
var _dbg_enq: Dictionary = {}

func _issue(u: Unit, kind: int, a, b, c) -> void:
	# Метка источника для зонда order_override_bug: в экспорте get_stack()
	# пуст, и марш [A] с перехватом по дороге считался снятием приказа игрока
	GameManager.probes.ctx = "attack_move"
	if kind == OQ_MOVE:
		if _OptSC.cmd_meter: _OptSC.cmd_src = "attack_move"
		u.command_move(a, false, b, false, true, c)
		if _OptSC.cmd_meter: _OptSC.cmd_src = ""
	else:
		u.command_attack(a, bool(b))
	GameManager.probes.ctx = ""
	if Unit.dbg_order_src:
		var src: Variant = _dbg_enq.get(u.get_instance_id())
		if src != null:
			var parts: PackedStringArray = String(src).split("@")
			u.dbg_src = "q:%s ждал %d кадр" % [parts[0], Engine.get_physics_frames() - int(parts[1])]
			_dbg_enq.erase(u.get_instance_id())

func _drain_orders() -> void:
	if _oq_ids.is_empty():
		return
	var t0: int = Time.get_ticks_usec()
	var n := 0
	while not _oq_ids.is_empty():
		if n >= ORDER_MIN_PER_FRAME and Time.get_ticks_usec() - t0 > ORDER_BUDGET_USEC:
			break
		var id: int = int(_oq_ids.pop_front())
		var rec: Variant = _oq.get(id)
		if rec == null:
			continue
		_oq.erase(id)
		var r: Array = rec
		var sid: int = int(r[2])
		_oq_pending[sid] = maxi(int(_oq_pending.get(sid, 1)) - 1, 0)
		var raw = r[0]
		# Правило 5: проверка на СЫРОЙ ссылке до приведения
		if not is_instance_valid(raw) or (raw as Unit).is_dead():
			continue
		var tgt = r[3]
		if int(r[1]) == OQ_ATTACK and (not is_instance_valid(tgt) \
				or (tgt is Unit and (tgt as Unit).is_dead()) \
				or (tgt is Building and (tgt as Building).is_dead())):
			continue
		var ti: int = Time.get_ticks_usec()
		_issue(raw as Unit, int(r[1]), tgt, r[4], r[5])
		oq_issue_max_us = maxi(oq_issue_max_us, Time.get_ticks_usec() - ti)
		oq_issued += 1
		oq_wait_max = maxi(oq_wait_max, Engine.get_physics_frames() - int(r[6]))
		n += 1

## Снять ещё не отданные приказы отряда (отмена режима, прибытие)
func _drop_orders(sid: int) -> void:
	if int(_oq_pending.get(sid, 0)) <= 0:
		return
	for id in _oq.keys():
		if int((_oq[id] as Array)[2]) == sid:
			_oq.erase(id)
			oq_dropped += 1
	_oq_pending.erase(sid)

func _sid_of(u: Unit) -> int:
	return u.squad_id

func _has_pending(sid: int) -> bool:
	return int(_oq_pending.get(sid, 0)) > 0

## Свой генератор: общий randf() сдвинул бы сеяные жребии партии
var _rng := RandomNumberGenerator.new()
var _atk_sink: Array = []

## ── СТЕНДАМ: ЦЕНА КОМАНДИРА ПО КАДРАМ ─────────────────────────────────────
## frame_usec — мкс _physics_process в кадре, где было что обслуживать;
## frame_scans — сканов в этом кадре; scans_by_sec — сканов по секундам
var stat_on: bool = false
var frame_usec: PackedInt32Array = PackedInt32Array()
var frame_scans: PackedInt32Array = PackedInt32Array()
var scans_by_sec: PackedInt32Array = PackedInt32Array()
var _stat_t0: int = 0
func stat_reset() -> void:
	frame_usec = PackedInt32Array()
	frame_scans = PackedInt32Array()
	scans_by_sec = PackedInt32Array()
	_stat_t0 = Unit.game_ms()
	stat_on = true
	oq_queued = 0; oq_issued = 0; oq_dropped = 0; oq_depth_max = 0; oq_wait_max = 0
	oq_issue_max_us = 0; tick_max_us = 0

## ── ЧАСТОТА ОТРЯДНОГО СКАНА ──────────────────────────────────────────────
## ТЗ просит 0.2-0.4 с. Взято 0.3: на 0.2 отряд дёргается между целями в
## свалке (цель меняется чаще, чем боец успевает до неё дойти), на 0.4
## лучник успевает пройти мимо цели, стоящей на краю его дальности
const AM_TICK_SEC := 0.5    # два такта в секунду (ТЗ 18.11.2026; было 0.3)

## ═══════════════════════════════════════════════════════════════════════════
## РАДИУС ВСТУПЛЕНИЯ В БОЙ — ЭТО ДЛИНА ОРУЖИЯ, А НЕ «СКОЛЬКО ВИДНО»
## ═══════════════════════════════════════════════════════════════════════════
## ЖАЛОБА ВЛАДЕЛЬЦА (23.09.2026): «марширует три отряда, видят одного гоблина
## — вся армия бросает марш и толпой бежит за ним». Причин было ДВЕ, и каждой
## хватало по отдельности:
##   1) ПОЛ РАДИУСА 14 м. Он писался как «пехота видит перед собой», но
##      вступление в бой — это не зрение, а ДОСЯГАЕМОСТЬ: копейщик с копьём
##      в 2 м, увидев цель за четырнадцать, шёл к ней. Три отряда видели
##      одного и того же гоблина и шли втроём.
##   2) ЦЕЛЬ НЕ ОТПУСКАЛАСЬ. Взяв её один раз, отряд держал её, пока она
##      жива, — то есть гнался. Убегающий гнолл уводил за собой всю армию.
##
## Теперь радиус = дальность оружия плюс один шаг запаса, с полом по
## СОБСТВЕННОМУ радиусу инициативы бойца (AGGRO_RADIUS 5 м, ТЗ 20.09.2026).
## У копейщика выходит 5 м, у лучника — его 25: стрелок бьёт с места ровно
## настолько, насколько достаёт, и никуда не идёт.
const AM_SCAN_MULT := 1.15        # запас поверх дальности оружия
const AM_ENGAGE_MARGIN := 2.0     # плюс шаг: цель у самой кромки не мигает
const AM_SCAN_MAX := 40.0         # дальше отряд на марше не отвлекается

## ПОВОДОК БОЯ: насколько отряд вправе сойти с маршрута ради драки.
## Без него «не гнаться» невыполнимо в принципе: цель, отступившая на шаг,
## каждый такт остаётся в радиусе — и отряд идёт за ней бесконечно малыми
## шагами. Мерится от точки, где бой ЗАВЯЗАЛСЯ (st["hold"]), а не от линии
## марша: линия у отряда, уже свернувшего к врагу, ничего не ограничивает.
## Восемь метров — это глубина боевого построения плюс пара шагов
const AM_LEASH := 8.0

## ═══════════════════════════════════════════════════════════════════════════
## УДАР ВО ФЛАНГ — РАЗВОРАЧИВАЕТСЯ ВСЯ ГРУППА (ТЗ 10.10.2026, блок 2)
## ═══════════════════════════════════════════════════════════════════════════
## «Во фланг идущей армии из 15 отрядов врезаются 2 — вся армия, включая
## лучников и дальние отряды, разворачивается, подавляет угрозу, добивает и
## возобновляет марш». Раньше каждый отряд видел только врага в длине своего
## оружия: хвост колонны шёл дальше, пока голову рубили. Теперь у ГРУППЫ
## (одного клика [A]) есть общая УГРОЗА: враг, найденный сканом любого отряда
## группы, ИЛИ тот, кто ударил любой её отряд (squad_mark_hit запоминает
## ударившего — так видны и стрелки, бьющие издали). Отряды группы в
## AM_ASSIST_R от угрозы идут на неё: пехота — приказом атаки на её отряд,
## стрелки — подходом на 0.8 дальности, затем обычный скан даёт им цель.
## Поводок такого боя — AM_ASSIST_LEASH, а не 8 м: иначе отряд, пошедший на
## помощь, разворачивался бы обратно на полдороге. Угроза протухает за
## AM_THREAT_SEC без подтверждения; цели нет — отряды возвращаются к маршу
## тем же _resume_march. Сканов не прибавилось: угроза — запись на группу.
## Радиус помощи — не меньше AM_ASSIST_R и не меньше габарита самой группы
## (замер qa_campaign B: голова армии из 15 отрядов была в 47-67 м от удара
## по хвосту, и при 45 м десять отрядов маршировали дальше, пока хвост гиб)
const AM_ASSIST_R := 90.0
const AM_ASSIST_LEASH := 100.0
const AM_THREAT_SEC := 2.0
const AM_HIT_SEC := 1.5

## ── КОЛОННА НЕ РВЁТСЯ (ТЗ 10.10.2026, блок 2; замер qa_campaign) ──────────
## Два вида разрыва на марше после стычки: (1) боец, добивавший врага после
## общего возобновления марша, по исчерпании цели встаёт «где стоит» — и
## остаётся в 100 м позади (его пост не в точке назначения); (2) задержавшиеся
## в бою идут хвостом в 20-40 м. Командир в каждый свой такт (скан не нужен —
## состав уже прочитан) переиздаёт марш «потерянным» и выравнивает ТЕМП:
## голова, ушедшая вперёд медианы дальше PACE_AHEAD при отставшем хвосте,
## идёт на PACE_SLOW; хвост дальше PACE_BEHIND — на PACE_FAST
const PACE_AHEAD := 4.0
const PACE_BEHIND := 6.0
const PACE_SLOW := 0.75
const PACE_FAST := 1.25
## Просвет вдоль хода, с которого колонна считается разорванной (м)
const PACE_GAP := 2.5
## ТЗ 21.11.2026 вечер (tail_catch_up): хвост догоняет авангард раньше и быстрее
const PACE_BEHIND_TAIL := 4.0
const PACE_FAST_TAIL := 1.4
func _pace_behind() -> float:
	return PACE_BEHIND_TAIL if _OptSC.tail_catch_up else PACE_BEHIND
func _pace_fast() -> float:
	return PACE_FAST_TAIL if _OptSC.tail_catch_up else PACE_FAST
## Пост дальше этого от точки назначения (сверх габарита строя) — боец «потерян»
const LOST_SLACK := 12.0
var lost_reissued: int = 0
const LOST_GAP_MS := 3000
const REJOIN_M := 14.0
const REJOIN_GAP_MS := 4000
var rejoins: int = 0
## Стендам: сколько раз отряд пошёл на угрозу группы / на ударившего
var assists: int = 0
## Сколько раз отряд группы Ctrl+N встал держать фронт (стендам)
var line_halts: int = 0
var hit_reacts: int = 0
var _grp_threat: Dictionary = {}     # grp -> {"foe": Node3D, "t": мс}

## Насколько близко к точке назначения считается «пришёл». Шире ARRIVE_RADIUS
## бойца: судим о ЦЕНТРЕ отряда, а он у шеренги в 60 человек гуляет
const AM_ARRIVE := 4.0

## ПОСЛЕ БОЯ МАРШ ВОЗОБНОВЛЯЕТСЯ НЕ МГНОВЕННО. Между «последний враг упал» и
## «отряд пошёл» нужна пауза: цель гибнет в одном такте, а соседний враг
## попадает в скан на следующем, и без паузы отряд успел бы отдать приказ на
## марш и тут же его отменить — на экране это читается как топтание
const AM_RESUME_GAP := 0.6

## Сколько ПОДРЯД тактов без единого врага нужно, чтобы счесть участок
## зачищенным. Один такт — это 0.3 с, и в свалке цель пропадает из скана на
## такт просто потому, что умерла последняя модель ближнего отряда
const AM_CLEAR_TICKS := 2

## sid -> {"dest": Vector3, "run": bool, "clear": int, "wait": float,
##         "fighting": bool}
var _am: Dictionary = {}
## Очередь обслуживания: та же схема, что у _sweep_morale
var _queue: Array = []
var _tick_t: float = 0.0

## Стендам и интерфейсу: сколько отрядов сейчас идут в режиме атаки
var active_count: int = 0
## Счётчики для стендов: сколько раз командир завязал бой и возобновил марш
var engagements: int = 0
var resumes: int = 0
## Сколько раз отряд оборвал погоню по поводку — стенд судит по этому числу
var leash_breaks: int = 0
## Сколько сканов сделано всего — стенд производительности сверяет с числом
## бойцов: он обязан расти от ЧИСЛА ОТРЯДОВ, а не от числа моделей
var scans: int = 0

# ═════════════════════════════════════════════════════════════════════════════
# ПУБЛИЧНЫЙ ВХОД: ТРИ КОМАНДЫ
# ═════════════════════════════════════════════════════════════════════════════

## [S] ДЕРЖАТЬ ПОЗИЦИЮ. Отряд встаёт, бросает преследование и бьёт только то,
## до чего достаёт с места. Attack-Move при этом снимается: это прямо
## противоположные приказы, и оставить оба означало бы, что отряд «стоит и
## одновременно идёт»
func stand_ground(sm: Node) -> void:
	if sm == null or not is_instance_valid(sm):
		return
	_cancel_for_selection(sm)
	sm.set_selection_stance(_UCfgSC.STANCE_DEFENSE)

## [C] ВОЛЬНО. Возврат к обычному поведению: свободное авто-агро, приказы
## исполняются как всегда. Тоже снимает Attack-Move — «вольно» и есть отмена
func at_ease(sm: Node) -> void:
	if sm == null or not is_instance_valid(sm):
		return
	_cancel_for_selection(sm)
	sm.set_selection_stance(_UCfgSC.STANCE_ATTACK)

## [A] АТАКА ПО ПУТИ. Точку даёт следующий клик (см. SelectionManager), сюда
## приходит уже готовая.
##
## ФОРМАЦИЮ ПЕРЕНОСИТ ТОТ ЖЕ КОД, ЧТО И ОБЫЧНЫЙ ПРИКАЗ. Марш вызывается через
## SelectionManager.march_selection_to — то есть через сетку блоков и перенос
## строя целиком (_issue_march_keeping_shape). Своей раскладки здесь нет и не
## должно быть: заведи её — и отряд, отправленный по [A], встал бы иначе, чем
## тот же отряд, отправленный ПКМ
## march = false — марш уже отдан вызывающим (строй по линии с боем,
## SelectionManager.attack_move_line): здесь только постановка на учёт
func attack_move(sm: Node, dest: Vector3, run: bool = false, march: bool = true) -> int:
	if sm == null or not is_instance_valid(sm):
		return 0
	dest.y = 0.0
	var sids: Dictionary = _selected_squads(sm)
	if sids.is_empty():
		return 0
	_drop_defense(sids)
	if march:
		sm.march_selection_to(dest, run)
	# ── У КАЖДОГО ОТРЯДА СВОЯ ТОЧКА И ПРИ КЛИКЕ (ТЗ 23.10.2026, п. 2-3) ────
	# Клик [A] группой раскладывает отряды сеткой/схемой Ctrl+N, а точкой
	# назначения у всех стояла точка клика: крайние отряды широкой группы
	# (пост дальше LOST_SLACK от неё) считались «потерянными», и командир
	# переводил их маршем В ЦЕНТР — армия на марше с боем стягивалась в одну
	# круглую кашу (скриншоты 23.10). Теперь точка — середина своих постов,
	# как у протяжки с боем
	var n_reg: int = _register_am(sids, dest, run, (not march) or _OptSC.am_own_dest)
	# Группа Ctrl+N со схемой — линия держит фронт (см. _tick_squad, 2в)
	var gi: int = int(sm.call("current_group_index")) if sm.has_method("current_group_index") else -1
	if gi >= 0 and not (sm.get("_group_layouts")[gi] as Dictionary).is_empty():
		for sid_l in sids:
			var e_l: Variant = _am.get(int(sid_l))
			if e_l != null:
				(e_l as Dictionary)["line"] = true
	return n_reg

## Отряд из бараков/замка к флажку — под [A] без нового марша (марш уже выдан
## зданием); точка — середина постов у флажка (GameManager.rally_attack_move)
func rally_attack_move(sid: int) -> bool:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null or ((sq as Dictionary)["members"] as Array).is_empty():
		return false
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	var d: Vector3 = _posts_centre(sid, Vector3(c.x, 0.0, c.y) if c != Vector2.INF else Vector3.ZERO)
	d.y = 0.0
	if c != Vector2.INF and Vector2(d.x - c.x, d.z - c.y).length() < AM_ARRIVE * 2.0:
		return false
	var one: Dictionary = {sid: true}
	_drop_defense(one)
	_register_am(one, d, true, false)
	return true

## Перед протяжкой с боем: снять «защиту», иначе разметка уйдёт в шаг фаланги
func prepare_attack_move(sm: Node) -> void:
	_drop_defense(_selected_squads(sm))

## Прежняя стойка отрядов, снятая _drop_defense и ещё не положенная в запись
## режима (_register_am идёт следом за prepare_attack_move / attack_move)
var _stance0: Dictionary = {}
var stance_restores: int = 0
var defense_drops: int = 0

func _drop_defense(sids: Dictionary) -> void:
	# ── [A] — НАДСТРОЙКА НАД СТОЙКОЙ (ТЗ 31.10.2026) ───────────────────────
	# «В Защите через атаку он должен идти, как если бы стоял, а я кликнул по
	# ближнему отряду, — и фаланга пошла». Стойка не меняется; встреченного
	# фаланга бьёт прямым приказом — переносом стены (am_keep_defense; снято
	# 23.11.2026: при am_drop_defense ветка была недостижима)
	# ── [A] СНИМАЕТ «ЗАЩИТУ» (ТЗ 20.11.2026, четвёртое письмо, п. 5; ручка
	# am_drop_defense — РАЗВОРОТ am_keep_defense 31.10) ─────────────────────
	# «При move-атаке сбрасывай жёсткий режим удержания позиции в пользу
	# свободного боя/наступления, чтобы бойцы не замирали и не зажимались».
	# Отряд переводится в «вольно» так же, как кнопкой стойки, и стойка по
	# прибытии НЕ возвращается: игрок видит на панели, в какой он стойке
	if _OptSC.am_drop_defense:
		for sid_d in sids:
			var sq_d: Variant = GameManager.squads.get(int(sid_d))
			if sq_d == null:
				continue
			var ch := false
			for m_d in ((sq_d as Dictionary)["members"] as Array):
				if m_d != null and is_instance_valid(m_d) and m_d.has_method("set_stance") 						and not (m_d as Unit).is_dead() 						and String((m_d as Unit).stance) == _UCfgSC.STANCE_DEFENSE:
					(m_d as Unit).set_stance(_UCfgSC.STANCE_ATTACK)
					ch = true
			# ТЗ 21.11.2026 вечер (am_defense_return — РАЗВОРОТ 20.11): «Защита»
			# возвращается, когда отряд дошёл и задача выполнена (_restore_stance
			# в cancel_squad), а на время хода и боя — «вольно»
			if ch and _OptSC.am_defense_return and not _stance0.has(int(sid_d)):
				var old_d: Variant = _am.get(int(sid_d))
				var s0d: String = String((old_d as Dictionary).get("stance0", "")) if old_d != null else ""
				_stance0[int(sid_d)] = s0d if s0d != "" else _UCfgSC.STANCE_DEFENSE
			elif _OptSC.am_defense_return and not ch and _am.has(int(sid_d)) and not _stance0.has(int(sid_d)):
				_stance0[int(sid_d)] = String((_am[int(sid_d)] as Dictionary).get("stance0", ""))
			if ch:
				GameManager.on_squad_stance(int(sid_d), _UCfgSC.STANCE_ATTACK)
				defense_drops += 1
		return
	# Отряд, которому велели идти с боем, обязан быть вправе идти: в стойке
	# ЗАЩИТА нет инициативы (авто-агро только перед фронтом), и марш с боем
	# вырождался бы в марш. Стойка ВОЗВРАЩАЕТСЯ при снятии режима (ТЗ
	# 28.10.2026, пятое письмо: «после прибытия — прежнее состояние»)
	for sid in sids:
		var sq: Variant = GameManager.squads.get(int(sid))
		if sq == null:
			continue
		var was: String = ""
		for m in ((sq as Dictionary)["members"] as Array):
			if m != null and is_instance_valid(m) and m.has_method("set_stance"):
				if was == "":
					was = String((m as Unit).stance)
				if String((m as Unit).stance) == _UCfgSC.STANCE_DEFENSE:
					(m as Unit).set_stance(_UCfgSC.STANCE_ATTACK)
		# Повторный [A] поверх действующего: прежняя стойка уже в записи —
		# нести её дальше, а не «атаку», в которую отряд переведён режимом
		var old: Variant = _am.get(int(sid))
		if old != null and String((old as Dictionary).get("stance0", "")) != "":
			was = String((old as Dictionary)["stance0"])
		if was != "" and not _stance0.has(int(sid)):
			_stance0[int(sid)] = was

## Вернуть отряду стойку, в которой он был до [A] (ручка am_stance_restore).
## Без клича: это не новый приказ игрока, а возврат к его прежнему
func _restore_stance(sid: int, st: Dictionary) -> void:
	if not _OptSC.am_stance_restore:
		return
	var was: String = String(st.get("stance0", ""))
	if was == "" or was == _UCfgSC.STANCE_ATTACK:
		return
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return
	var changed := false
	for m in ((sq as Dictionary)["members"] as Array):
		if m == null or not is_instance_valid(m) or not m.has_method("set_stance"):
			continue
		if (m as Unit).is_dead() or String((m as Unit).stance) == was:
			continue
		(m as Unit).set_stance(was)
		changed = true
	if changed:
		GameManager.on_squad_stance(sid, was)
		stance_restores += 1

## own_dest — у каждого отряда СВОЯ конечная точка: середина его постов (строй
## по линии с боем). Общая середина линии делала крайние отряды «потерянными»
## (_keep_column: пост дальше разброса от точки) — их переводили маршем в
## центр линии, и строй собирался кучей (зонд qa_tz1012/FormProbe am=1)
const AM_RUSH_PAD := 1.0
func _register_am(sids: Dictionary, dest: Vector3, run: bool, own_dest: bool = false) -> int:
	# Номер клика: отряды одного [A] идут ФРОНТОМ и делят чужую линию между
	# собой (см. _front_target), отряды разных кликов друг другу не соседи
	_group_seq += 1
	# ТЗ 21.11.2026 вечер: отряды штаба красного и орды тоже снимают «Защиту»
	# на ход с боем и возвращают её по приходу (у игрока это делает
	# prepare_attack_move перед кликом)
	if _OptSC.am_defense_return:
		var npc: Dictionary = {}
		for sid_n in sids:
			var sqn: Variant = GameManager.squads.get(int(sid_n))
			if sqn != null and int((sqn as Dictionary).get("faction", 0)) != Constants.FACTION_PLAYER:
				npc[int(sid_n)] = true
		if not npc.is_empty():
			_drop_defense(npc)
	for sid2 in sids:
		var d: Vector3 = dest
		# Марш отряда ещё в очереди раздачи клика (order_batch): постов нет,
		# их середина — место, где отряд стоит, и режим снимался «по прибытии».
		# До раздачи точка — сам клик, своя — в am_order_landed
		var pend: bool = false
		if own_dest and _OptSC.am_dest_after_queue:
			var smn: Node = get_parent()
			pend = smn != null and smn.has_method("order_pending") and bool(smn.call("order_pending", int(sid2)))
		if own_dest and not pend:
			d = _posts_centre(int(sid2), dest)
		# Повторный [A]: остаток очереди и темп прежнего режима — долой
		if _am.has(int(sid2)):
			_drop_orders(int(sid2))
			_pace_reset(int(sid2))
		var st0: String = String(_stance0.get(int(sid2), ""))
		_stance0.erase(int(sid2))
		_am[int(sid2)] = {
			"grp": _group_seq,
			"stance0": st0,
			"dest": d, "run": run, "clear": 0,
			"wait": 0.0, "fighting": false,
			# Точка, где отряд свернул с марша к врагу. Vector3.INF — не
			# свернул (значением, а не парой: правило 14)
			"hold": Vector3.INF,
			# Случайная фаза: первый скан где-то внутри интервала марша
			"next_scan": Unit.game_ms() + _rng.randi_range(0, SCAN_MARCH_MS),
		}
		# Курс приказа — от центра отряда в миг клика к его точке. Не
		# переписывается по дороге (в отличие от "mdir"): по нему судится,
		# впереди ли точка у отряда, которого бой унёс назад (_short_of_dest)
		var c0: Vector2 = GameManager.squad_centre_xz(int(sid2))
		if c0 != Vector2.INF:
			var cv := Vector2(d.x - c0.x, d.z - c0.y)
			if cv.length() > 1.0:
				(_am[int(sid2)] as Dictionary)["course0"] = cv.normalized()
		if pend:
			(_am[int(sid2)] as Dictionary)["dest_pending"] = true
		GameManager.squad_note_order(int(sid2), GameManager.ORDER_MOVE, d)
		GameManager.am_group_of[int(sid2)] = _group_seq
		GameManager.am_marching[int(sid2)] = d
	_stance0.clear()
	active_count = _am.size()
	_update_group_centres()
	return sids.size()

## Отложенный марш отряда роздан (SelectionManager._ob_drain): точка [A] —
## середина его постов, курс — заново
var am_dest_late: int = 0
var landed_lost: int = 0
func am_order_landed(sid: int) -> void:
	var e: Variant = _am.get(sid)
	if e == null or not (e as Dictionary).has("dest_pending"):
		return
	var st: Dictionary = e
	st.erase("dest_pending")
	var click: Vector3 = st["dest"]
	var d: Vector3 = _posts_centre(sid, click)
	var c0: Vector2 = GameManager.squad_centre_xz(sid)
	# ── МАРШ ИЗ ОЧЕРЕДИ ВЫБРОШЕН — ТОЧКА НЕ «ГДЕ СТОЮ» (ТЗ 23.11.2026, ручка
	# am_landed_guard) ── Запись очереди отсекает бойцов с устаревшим
	# player_gen, а его поднимает и ответный удар (command_attack forced из
	# take_damage): отряд, втянутый в стычку у брода, пока ждал раздачи,
	# марша не получал вовсе, его посты оставались под ногами, и середина
	# постов (точка [A]) ложилась в брод — отряд «дошёл» и вставал в русле
	# (qa_am_ford_all B3/B5). Посты не ближе к клику, чем сам отряд, — точкой
	# остаётся клик со сдвигом отряда от центра группы, марш выдаётся заново
	if _OptSC.am_landed_guard and c0 != Vector2.INF:
		var dc: float = Vector2(click.x - c0.x, click.z - c0.y).length()
		var dp: float = Vector2(click.x - d.x, click.z - d.z).length()
		if dc > AM_ARRIVE * 2.0 and dp > dc - AM_ARRIVE:
			var nd: Vector3 = click
			var gc: Variant = GameManager.am_group_centre.get(int(st.get("grp", 0)))
			if gc != null:
				nd = click + Vector3(c0.x - (gc as Vector3).x, 0.0, c0.y - (gc as Vector3).z)
			var lp: Vector2 = GameManager.nearest_passable(nd.x, nd.z) if not GameManager.is_passable(nd.x, nd.z) else Vector2(nd.x, nd.z)
			d = Vector3(lp.x, 0.0, lp.y) if lp.is_finite() else click
			st["dest"] = d
			var sq_l: Variant = GameManager.squads.get(sid)
			var alive_l: Array = []
			if sq_l != null:
				for m in ((sq_l as Dictionary)["members"] as Array):
					if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
						alive_l.append(m)
			landed_lost += 1
			if not alive_l.is_empty():
				var cv0 := Vector2(d.x - c0.x, d.z - c0.y)
				if cv0.length() > 1.0:
					st["course0"] = cv0.normalized()
					st["mdir"] = cv0.normalized()
				GameManager.squad_note_order(sid, GameManager.ORDER_MOVE, d)
				GameManager.am_marching[sid] = d
				_resume_march(sid, alive_l, d, bool(st.get("run", false)))
				am_dest_late += 1
				return
	st["dest"] = d
	if c0 != Vector2.INF:
		var cv := Vector2(d.x - c0.x, d.z - c0.y)
		if cv.length() > 1.0:
			st["course0"] = cv.normalized()
	GameManager.squad_note_order(sid, GameManager.ORDER_MOVE, d)
	GameManager.am_marching[sid] = d
	am_dest_late += 1

## Центр каждой группы [A] — медиана центров её отрядов; читает
## GameManager.squad_leg (одна дорога на группу, ручка am_group_route)
var _grp_centre_t: float = 0.0
const GRP_CENTRE_SEC := 0.5

func _update_group_centres() -> void:
	# Array, а не Packed: Packed-массив из словаря читается КОПИЕЙ, и append
	# в него терялся (зонд qa_am_map: 411 ошибок «index -1»)
	var xs: Dictionary = {}
	var zs: Dictionary = {}
	for sid in _am.keys():
		var c: Vector2 = GameManager.squad_centre_xz(int(sid))
		if c == Vector2.INF:
			continue
		var g: int = int((_am[sid] as Dictionary).get("grp", 0))
		if not xs.has(g):
			xs[g] = []
			zs[g] = []
		(xs[g] as Array).append(c.x)
		(zs[g] as Array).append(c.y)
	GameManager.am_group_centre.clear()
	for g in xs.keys():
		var ax: Array = xs[g]
		var az: Array = zs[g]
		ax.sort()
		az.sort()
		var n: int = ax.size()
		if n == 0:
			continue
		var h: int = n / 2
		var mx: float = float(ax[h]) if n % 2 == 1 else (float(ax[h - 1]) + float(ax[h])) * 0.5
		var mz: float = float(az[h]) if n % 2 == 1 else (float(az[h - 1]) + float(az[h])) * 0.5
		GameManager.am_group_centre[g] = Vector3(mx, 0.0, mz)

## Середина постов отряда (куда его поставил последний приказ)
func _posts_centre(sid: int, fallback: Vector3) -> Vector3:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return fallback
	var acc := Vector3.ZERO
	var n := 0
	for m in ((sq as Dictionary)["members"] as Array):
		if m == null or not is_instance_valid(m) or (m as Unit).is_dead():
			continue
		acc += (m as Unit).post_pos
		n += 1
	if n == 0:
		return fallback
	acc /= float(n)
	acc.y = 0.0
	return acc

## Снять режим у отряда (любой новый приказ игрока это делает — см.
## SelectionManager: ПКМ и клавиши стоек зовут cancel_squad)
func cancel_squad(sid: int) -> void:
	_drop_orders(sid)
	if not _watch.is_empty():
		_watch.erase(sid)
	var e: Variant = _am.get(sid)
	if e != null:
		_am.erase(sid)
		GameManager.am_group_of.erase(sid)
		GameManager.am_marching.erase(sid)
		active_count = _am.size()
		_pace_reset(sid)
		_restore_stance(sid, e as Dictionary)

## Снять темп колонны со всех бойцов отряда
func _pace_reset(sid: int) -> void:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m):
			(m as Unit).pace_mult = 1.0

## Стрелок ли боец для командира: по роду войск (am_ranged_by_kind), а не по
## pursues_target() — тот ложен и у копейщика в «Защите» (стойка держит место)
func _ranged(u: Unit) -> bool:
	if _OptSC.am_ranged_by_kind:
		return u.ranged_kind()
	return not u.pursues_target()

func is_attack_moving(sid: int) -> bool:
	return _am.has(sid)

## В стычке ли отряд Attack-Move (false — идёт маршем или режима нет)
func is_fighting(sid: int) -> bool:
	var e: Variant = _am.get(sid)
	return e != null and bool((e as Dictionary)["fighting"])

## Куда идёт отряд в режиме атаки (Vector3.INF — не идёт). Значением, а не
## парой: правило 14 (ответ парой — тоже аллокация)
func attack_move_dest(sid: int) -> Vector3:
	var e: Variant = _am.get(sid)
	if e == null:
		return Vector3.INF
	return (e as Dictionary)["dest"]

# ═════════════════════════════════════════════════════════════════════════════
# ТИК: ОДИН СКАН НА ОТРЯД, ОЧЕРЕДЬЮ ПО КАДРАМ
# ═════════════════════════════════════════════════════════════════════════════

## Замер подсистемы (perf_config.sys_meter, зонд qa_log_1103): одна проверка bool
func _physics_process(delta: float) -> void:
	if not _SysM.sys_meter:
		_physics_process_sysm(delta)
		return
	var _t0: int = Time.get_ticks_usec()
	_physics_process_sysm(delta)
	_SysM.sys_add("squad_cmd", Time.get_ticks_usec() - _t0)

func _physics_process_sysm(delta: float) -> void:
	if not _watch.is_empty():
		_watch_tick()
	if _am.is_empty() and _oq_ids.is_empty():
		if not _queue.is_empty():
			_queue.clear()
		if not _grp_pairs.is_empty():
			_grp_pairs.clear()
		if not _grp_threat.is_empty():
			_grp_threat.clear()
		if not _grp_span.is_empty():
			_grp_span.clear()
		return
	var t_us: int = Time.get_ticks_usec() if stat_on else 0
	var sc0: int = scans
	_physics_body(delta)
	if stat_on:
		frame_usec.append(Time.get_ticks_usec() - t_us)
		frame_scans.append(scans - sc0)
		var sec: int = (Unit.game_ms() - _stat_t0) / 1000
		while scans_by_sec.size() <= sec:
			scans_by_sec.append(0)
		scans_by_sec[sec] += scans - sc0

func _physics_body(delta: float) -> void:
	_drain_orders()
	if _am.is_empty():
		if not GameManager.am_group_of.is_empty():
			GameManager.am_group_of.clear()
			GameManager.am_group_centre.clear()
		if not GameManager.am_marching.is_empty():
			GameManager.am_marching.clear()
		return
	_grp_centre_t -= delta
	if _grp_centre_t <= 0.0:
		_grp_centre_t = GRP_CENTRE_SEC
		_update_group_centres()
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = AM_TICK_SEC
		# Не разобранный остаток прежнего такта дорабатывается сейчас же:
		# никто не обслуживается реже раза в период
		_queue = _am.keys() if _queue.is_empty() else _queue + _am.keys()
	if _queue.is_empty():
		return
	# Доля очереди на этот кадр — вся очередь укладывается в период такта
	var per: int = maxi(int(ceil(float(_am.size()) * delta / AM_TICK_SEC)), 1)
	while per > 0 and not _queue.is_empty():
		per -= 1
		var tt: int = Time.get_ticks_usec()
		_tick_squad(int(_queue.pop_back()), delta)
		tick_max_us = maxi(tick_max_us, Time.get_ticks_usec() - tt)

func _tick_squad(sid: int, _delta: float) -> void:
	var e: Variant = _am.get(sid)
	if e == null:
		return
	var st: Dictionary = e
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		cancel_squad(sid)
		return
	# Марш ещё в очереди клика — командир ждёт (потолок: очередь пуста)
	if st.has("dest_pending"):
		var smp: Node = get_parent()
		if smp != null and smp.has_method("order_pending") and bool(smp.call("order_pending", sid)):
			return
		am_order_landed(sid)
	# СОСТАВ ЧИТАЕТСЯ НАПРЯМУЮ: squad_members() не читатель — опустевший отряд
	# он РАСПУСКАЕТ прямо в геттере (см. CLAUDE.md)
	var members: Array = (sq as Dictionary)["members"]
	var alive: Array = []
	for m in members:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			alive.append(m)
	if alive.is_empty():
		cancel_squad(sid)
		return
	var lead: Unit = alive[0]
	var centre: Vector2 = GameManager.squad_centre_xz(sid)
	if centre == Vector2.INF:
		return
	var cpos := Vector3(centre.x, 0.0, centre.y)
	# Направление хода к точке — сектор марша для дошедшего (см. _in_march_cone)
	if _OptSC.am_own_dest:
		var dd: Vector3 = (st["dest"] as Vector3) - cpos
		dd.y = 0.0
		if dd.length() >= AM_ARRIVE * 2.0:
			st["mdir"] = Vector2(dd.x, dd.z).normalized()

	# ── 0. МОНАХИ — ПОДДЕРЖКА, А НЕ БОЙ (ТЗ 22.10.2026) ────────────────────
	# Отряд монахов в [A] шёл на угрозу группы «как пехота — вплотную»
	# (_assist_move, stand 1 м: у монаха pursues_target = да), а пока армия
	# рубилась, продолжал марш к точке приказа и обгонял её — гиб первым
	if _OptSC.monk_rear and not lead.is_combatant():
		_support_tick(sid, st, alive, cpos)
		return

	# ── 1. ПОВОДОК: ДАЛЕКО ЛИ ОТРЯД УШЁЛ ОТ МЕСТА СТЫЧКИ ──────────────────
	# Стоит ПЕРВЫМ, до скана: отряд, уже утянутый за убегающим, обязан
	# вернуться к маршу, даже если враг всё ещё в радиусе. Иначе «не гнаться»
	# не выполняется ни при каком радиусе — цель просто пятится
	var hold: Vector3 = st["hold"]
	var leash: float = float(st.get("leash", AM_LEASH))
	if hold != Vector3.INF and cpos.distance_to(hold) > leash:
		st["hold"] = Vector3.INF
		st["clear"] = AM_CLEAR_TICKS
		st["wait"] = 0.0
		leash_breaks += 1
		if bool(st["fighting"]):
			st["fighting"] = false
			resumes += 1
			_resume_march(sid, alive, st["dest"], bool(st["run"]))
		return

	# ── 2. ВРАГ В ДОСЯГАЕМОСТИ? ОДИН СКАН, ОТ ЦЕНТРА ОТРЯДА ───────────────
	# Адаптивно — скан по расписанию отряда, между сканами — последний враг
	var foe: Node3D = null
	var now_s: int = Unit.game_ms()
	var do_scan: bool = true
	if _OptSC.am_adaptive:
		do_scan = now_s >= int(st.get("next_scan", 0))
		if not do_scan:
			var raw_f: Variant = st.get("foe")
			if typeof(raw_f) == TYPE_OBJECT and is_instance_valid(raw_f) \
					and not (raw_f as Unit).is_dead() \
					and Vector2((raw_f as Unit).global_position.x - cpos.x,
						(raw_f as Unit).global_position.z - cpos.z).length() <= _scan_radius(lead) * 1.25:
				foe = raw_f
				# ── ЗАПОМНЕННЫЙ ВРАГ ТОЖЕ ПРОХОДИТ СЕКТОР (ТЗ 29.10.2026, п. 4) ──
				# Между сканами отряд держал последнего врага без проверки
				# сектора: беглец орды, проскочивший мимо отряда (в 6 м он
				# «вплотную»), уводил весь отряд за спину на 6-10 м — отряд
				# в [A], вышедший из [S], «откатывался» за остатком волны
				if _OptSC.am_cone_memory and not _in_march_cone(st, cpos, foe):
					foe = null
					st.erase("foe")
					do_scan = now_s - int(st.get("last_scan", 0)) >= SCAN_MIN_GAP_MS
			elif bool(st["fighting"]) and st.has("foe"):
				# Враг отряда пал или ушёл посреди боя — скан вне очереди
				st.erase("foe")
				if now_s - int(st.get("last_scan", 0)) >= SCAN_MIN_GAP_MS:
					do_scan = true
	if do_scan:
		foe = _scan_enemy(lead, cpos, _scan_radius(lead))
		if foe != null and not _in_march_cone(st, cpos, foe):
			foe = null
		st["last_scan"] = now_s
		if foe != null:
			st["foe"] = foe
		else:
			st.erase("foe")
		if _OptSC.am_adaptive:
			st["next_scan"] = now_s + _scan_interval_ms(st, lead, foe != null)
	var grp: int = int(st.get("grp", 0))
	var far_threat := false
	if foe != null:
		_grp_threat[grp] = {"foe": foe, "t": Unit.game_ms()}
	else:
		# 2б. Нас бьют издали или во фланг — ударивший и есть угроза группы
		foe = _hit_foe(sid, lead)
		if foe != null and not _in_march_cone(st, cpos, foe, AM_HIT_CONE_COS):
			foe = null
		if foe != null:
			hit_reacts += 1
			_grp_threat[grp] = {"foe": foe, "t": Unit.game_ms()}
			far_threat = true
		else:
			# 2в. Угроза группы рядом — разворачиваемся на неё всей армией
			foe = _group_threat_foe(grp, cpos)
			if foe != null and not _in_march_cone(st, cpos, foe) and not _group_fight_near(foe, cpos) and not _rear_fight(st, grp, cpos, foe):
				foe = null
			# ── ЛИНИЯ ДЕРЖИТ ФРОНТ (ТЗ 23.10.2026, п. 3) ─────────────────
			# Группа со схемой Ctrl+N: центр упёрся в противника — остальные
			# отряды НЕ бегут к нему, а встают на месте строем и держат фронт;
			# свой враг в досягаемости (скан выше) или удар по отряду берут
			# их в бой штатно. Угроза ушла — марш дальше той же схемой
			if foe != null and _OptSC.group_line_hold and bool(st.get("line", false)):
				st["clear"] = 0
				st["wait"] = AM_RESUME_GAP
				if hold == Vector3.INF:
					st["hold"] = cpos
				if not bool(st["fighting"]):
					st["fighting"] = true
					engagements += 1
					line_halts += 1
					_pace_reset(sid)
					var fwd: Vector3 = GameManager.squad_course(sid)
					for u_h in alive:
						var uh := u_h as Unit
						if uh.state == Unit.State.MOVING:
							var hp: Vector3 = uh.global_position
							hp.y = 0.0
							_enqueue(uh, sid, OQ_MOVE, hp, fwd, false)
				return
			if foe != null:
				far_threat = true
				if not bool(st["fighting"]):
					assists += 1
	# ── 2г. ЧАСТЬ ОТРЯДА УЖЕ РУБИТСЯ — В БОЙ ИДЁТ ВЕСЬ ОТРЯД (письмо 12.11.2026,
	# ручка am_squad_engage) ─────────────────────────────────────────────────
	# Скан идёт от МЕДИАНЫ на ~5 м; голова колонны, схватившаяся сама (личное
	# агро, ответ на удар вне сектора), центру не видна, а ветка «кто-то ещё
	# рубится» ниже работает только у отряда, уже признанного дерущимся. Итог —
	# раскол: голова дерётся, хвост маршем дошёл до точки, «отметился» и только
	# потом развернулся назад. Цель рубящегося бойца — угроза всего отряда:
	# подход строем к ней, рубку даёт обычный скан на подходе
	if foe == null and _OptSC.am_squad_engage and lead.is_combatant():
		var cf: Unit = _contact_foe(alive)
		if cf != null:
			if cf.squad_id > 0:
				st["csid"] = cf.squad_id
			if not bool(st["fighting"]):
				engage_joins += 1
		else:
			# Сцепка оборвалась (голова прошла мимо или враг отшагнул), а чужой
			# отряд жив и рядом — отряд ДОБИВАЕТ его, а не возвращается к маршу
			cf = _squad_foe_near(int(st.get("csid", 0)), cpos, ENGAGE_KEEP_R)
			if cf == null:
				st.erase("csid")
		if cf != null:
			foe = cf
			far_threat = true
			_grp_threat[grp] = {"foe": cf, "t": Unit.game_ms()}
	# ── 2д. СТРЕЛКИ ПОДДЕРЖИВАЮТ БОЙ СВОИХ ВПЕРЕДИ (жалоба 20.11.2026, ручка
	# am_archer_support) ─────────────────────────────────────────────────────
	# Скан идёт от центра на 1.15 дальности + 2 м. Отряд лучников, получивший
	# [A] в точку за своим фронтом (у себя под ногами, в 25-45 м от свалки),
	# врага не видел: «дошёл», режим снимался, и отряд вставал в покой за
	# дальностью лука — «не подходят и не стреляют» (qa_am_archers_save A:
	# 0 из 120 выстрелили за 20 с при своих копейщиках в рубке в 18 м впереди).
	# Свой отряд дерётся в (дальность + AM_SUPPORT_R) — его противник и есть
	# цель подхода: строем на рубеж стрельбы, дальше — обычная линия стрельбы
	# за тылом своих. На марше — только в секторе хода; у своей точки сектора нет
	if foe == null and _OptSC.am_archer_support and lead.is_combatant() \
			and _ranged(lead) and lead.stat_id != "catapult":
		var sf: Unit = _support_foe(sid, st, lead, cpos)
		if sf != null:
			if not bool(st["fighting"]):
				support_joins += 1
			foe = sf
			far_threat = true
	# ── БЕГУЩИЙ ПОД БЕЛЫМ ФЛАГОМ — НЕ ЦЕЛЬ МАРША (ТЗ 20.11.2026, четвёртое
	# письмо, п. 5; ручка am_no_panic_chase) ─────────────────────────────
	# Угроза группы, сцепка, удар издали и поддержка своих сектор марша не
	# проверяют, и паникующий, разбежавшийся по полю, разворачивал отряд
	# назад: стрелки шли «добивать» бегущих вместо движения по приказу
	if foe != null and _flee_skip(st, lead, cpos, foe):
		foe = null
		far_threat = false
		st.erase("foe")
		if int(st.get("csid", 0)) > 0 and GameManager.squad_panicked(int(st["csid"])):
			st.erase("csid")
	if foe != null and far_threat:
		st["leash"] = AM_ASSIST_LEASH
		# ДАЛЬНЯЯ УГРОЗА — ПОДХОД СТРОЕМ, А НЕ ПРИКАЗ АТАКИ. Несфорсированный
		# command_attack на цель в 60 м марш игрока не перебивает (замер B:
		# все 15 «в бою», а голова уходила дальше), а стрелок цель за
		# дальностью бросает вовсе. Отряд идёт к угрозе: стрелок — на 0.8
		# дальности, пехота — вплотную; рубку даёт обычный скан на подходе
		var fpos: Vector3 = foe.global_position
		fpos.y = 0.0
		# Подход — к СВОЕМУ участку чужой линии (раскладка фронт-на-фронт),
		# а не всей группой в одну точку угрозы: иначе фронт сжимался
		# (qa_tz0925 C4: 57 из 108 м)
		var fsid0: int = _front_target(sid, st, cpos, foe)
		if _OptSC.am_assist_pair_hold:
			fsid0 = _assist_pair(st, cpos, fsid0)
		if fsid0 > 0:
			var fc: Vector2 = GameManager.squad_centre_xz(fsid0)
			if fc != Vector2.INF:
				fpos = Vector3(fc.x, 0.0, fc.y)
		var reach: float = _scan_radius(lead)
		var stand: float = lead.attack_range * 0.8 if _ranged(lead) else 1.0
		if cpos.distance_to(fpos) > reach:
			st["clear"] = 0
			st["wait"] = AM_RESUME_GAP
			if hold == Vector3.INF:
				st["hold"] = cpos
			if not bool(st["fighting"]):
				st["fighting"] = true
				engagements += 1
				_pace_reset(sid)
			# Переприказ — только если угроза сместилась или прошло 2 с:
			# иначе каждый такт (0.3 с) будил бы и перестраивал весь отряд
			var now_a: int = Unit.game_ms()
			var last_p: Variant = st.get("assist_p")
			if last_p == null or (last_p as Vector3).distance_to(fpos) > 6.0 					or now_a - int(st.get("assist_t", 0)) > 2000:
				if _OptSC.cmd_other_stacks:
					_as_why = "первый" if last_p == null else (("сдвиг%d" % (int((last_p as Vector3).distance_to(fpos) / 5.0) * 5)) if (last_p as Vector3).distance_to(fpos) > 6.0 else "срок")
					_as_why += "/фронт" if fsid0 > 0 else "/враг"
					if int(st.get("as_fsid", 0)) != fsid0: _as_why += "/смена"
					st["as_fsid"] = fsid0
				st["assist_p"] = fpos
				st["assist_t"] = now_a
				if _OptSC.am_assist_busy and _busy_frac(alive) >= AM_BUSY_FRAC:
					assist_busy_skips += 1
				else:
					_assist_move(sid, alive, cpos, fpos, stand)
			return
	elif foe != null:
		st["leash"] = maxf(float(st.get("leash", AM_LEASH)), AM_LEASH) \
			if bool(st["fighting"]) else AM_LEASH
		# Конница: разгон, таран и прорыв уносят отряд дальше пехотных 8 м —
		# поводок стычки у неё свой (ТЗ 18.11.2026, п. 4)
		if lead.charge_range > 0.0 and lead.charge_push_mult > 1.0 and _OptSC.am_cav_scan_pad > 0.0:
			st["leash"] = maxf(float(st["leash"]), lead.chase_leash())
	if foe != null:
		st["clear"] = 0
		st["wait"] = AM_RESUME_GAP
		if hold == Vector3.INF:
			st["hold"] = cpos
		if not bool(st["fighting"]):
			st["fighting"] = true
			engagements += 1
			_pace_reset(sid)
			if _OptSC.wall_charge_am:
				_am_rush(sid)
		# Приказ ОДИН на отряд и не «forced»: замок цели игрока здесь не
		# ставится намеренно. Замок снимается только новым приказом, а отряд
		# обязан ВЕРНУТЬСЯ к маршу сам, как только врага не станет.
		# ЦЕЛЬ ПЕРЕНАЗНАЧАЕТСЯ КАЖДЫЙ ТАКТ, И ЭТО НЕ РАСТОЧИТЕЛЬСТВО: ушедшая
		# за радиус цель просто перестаёт приходить из скана, и бойцы
		# остаются без неё — то есть отпускают её сами, без отдельной ветки
		# «прекратить погоню»
		# ── ФРОНТ НА ФРОНТ (ТЗ 25.09.2026, п. 4) ─────────────────────────
		# Цель — не «ближайший враг», а чужой отряд ПРЯМО ПЕРЕД этим отрядом
		# (раскладка по ширине фронта на всю группу клика), и каждый боец
		# берёт из него СВОЮ жертву. Прежде здесь стоял command_attack(foe,
		# false) каждому: у НЕфорсированного приказа нет разбора по моделям
		# (squad_pick_member — только при forced), и весь отряд шёл в одну
		# модель — пять отрядов сплющивались в одну молотилку
		var fsid: int = _front_target(sid, st, cpos, foe)
		# Прямой приказ «Защите» (_def_forced, am_keep_defense) снят 23.11.2026:
		# [A] снимает «Защиту» (am_drop_defense), приказ всегда нефорсированный
		var dforced: bool = false
		if fsid > 0:
			if _OptSC.am_order_queue:
				_atk_sink.clear()
				GameManager.squad_attack_squad(sid, fsid, dforced, _atk_sink)
				var k := 0
				while k + 1 < _atk_sink.size():
					if _OptSC.am_keep_engaged and _engaged_at_reach(_atk_sink[k] as Unit):
						keep_engaged_skips += 1
						k += 2
						continue
					# Стрелок идёт на ячейку линии (archer_declump) — приказ
					# атаки «фронт на фронт» его с дороги не снимает: подход к
					# цели вёл его прямо в соседний отряд стрелков
					if _OptSC.archer_declump and (_atk_sink[k] as Unit).line_walk_until_ms > Unit.game_ms():
						k += 2
						continue
					_enqueue(_atk_sink[k] as Unit, sid, OQ_ATTACK, _atk_sink[k + 1], dforced, null)
					k += 2
			else:
				GameManager.squad_attack_squad(sid, fsid, dforced)
		else:
			# Враг без отряда (туша, тролль, босс): тот же порядок, что у
			# squad_attack_squad, — кто уже бьёт его или кого-то в досягаемости,
			# приказа не получает; стрелку за дальностью не раздаётся вовсе
			# (живая партия 10.11.2026, ручка squad_atk_sticky)
			var fpos_s: Vector3 = foe.global_position
			for u in alive:
				var us := u as Unit
				if _OptSC.squad_atk_sticky and us != null:
					var ct = us.attack_target
					var ur: float = us.attack_range
					if ct != null and is_instance_valid(ct) and not (ct is Unit and (ct as Unit).is_dead()):
						if ct == foe:
							continue
						if us.global_position.distance_to((ct as Node3D).global_position) <= ur + 1.0:
							continue
					if not dforced and _ranged(us) \
							and us.global_position.distance_to(fpos_s) > ur:
						continue
				# ── БЕЗ КАЧЕЛЕЙ ПО ТУШАМ (ТЗ 19.11.2026, п. 9) ───────────────
				# Зонд qa_lair_route: у пня три тролля и туша, приказ шёл каждый
				# такт — боец с соседним троллем за досягаемостью перецеливался
				# на «ближайшего» (два равных менялись местами), а бросивший цель
				# поводком тут же получал её снова (≈ 4 тыс. постановок за бой).
				# Живой чужой боец не дальше нового + AM_FOE_KEEP_M — свой; ту же
				# цель тому же бойцу — не чаще AM_FOE_REGIVE_MS
				if _OptSC.am_foe_sticky and us != null:
					var ct2 = us.attack_target
					if ct2 != null and is_instance_valid(ct2) and ct2 is Unit and not (ct2 as Unit).is_dead() \
							and (ct2 as Unit).faction != us.faction \
							and us.global_position.distance_to((ct2 as Node3D).global_position) \
								<= us.global_position.distance_to(fpos_s) + AM_FOE_KEEP_M:
						continue
					var uid2: int = us.get_instance_id()
					var gv: Variant = _foe_given.get(uid2)
					var now_g: int = Unit.game_ms()
					if gv != null and int((gv as PackedInt64Array)[0]) == foe.get_instance_id() \
							and now_g - int((gv as PackedInt64Array)[1]) < AM_FOE_REGIVE_MS:
						foe_regive_skips += 1
						continue
					if _foe_given.size() > 6000:
						_foe_given.clear()
					_foe_given[uid2] = PackedInt64Array([foe.get_instance_id(), now_g])
				if _OptSC.archer_declump and us != null and us.line_walk_until_ms > Unit.game_ms():
					continue                 # идёт на ячейку линии (archer_declump)
				_enqueue(us, sid, OQ_ATTACK, foe, dforced, null)
		GameManager.squad_note_order(sid, GameManager.ORDER_ATTACK,
			foe.global_position, foe)
		# ── СТРЕЛКИ ВНЕ ДАЛЬНОСТИ ПОДТЯГИВАЮТСЯ ПОШТУЧНО (ТЗ 28.10.2026) ────
		# Скан берёт врага на 1.15 дальности + 2 м, а нефорсированный приказ
		# атаки стрелок за дальностью бросает («гнаться не буду») и стоит без
		# цели до следующего такта: задние ряды и дальний фланг замирали, не
		# стреляя. Кому до цели дальше дальности — шаг на 0.8 дальности (вместо
		# приказа атаки в очереди), кто достаёт — стреляет, не сходя с места
		if _OptSC.am_archer_standoff and _ranged(lead) and lead.is_combatant():
			_archers_close_in(sid, st, alive, fsid, foe)
		return
	# ── 2г. ПОСТРОЙКИ ПО ХОДУ (ТЗ 22.10.2026) ────────────────────────────
	# Чужих бойцов рядом нет, а в секторе марша стоит чужая постройка —
	# отряд встаёт и сносит её, потом марш продолжается (прежде здания
	# Attack-Move не замечал вовсе). Приказ — принудительный: несфорсированный
	# бросает цель за досягаемостью, а до стены надо дойти
	if _OptSC.am_buildings and lead.is_combatant():
		var bld: Building = null
		var rb: Variant = st.get("bld")
		var goal_b: Building = _goal_of(st) if _OptSC.am_building_goal else null
		if rb != null and is_instance_valid(rb) and not (rb as Building).is_dead():
			bld = rb
		elif do_scan or rb != null:
			bld = _scan_building(st, lead, cpos)
		# Цель группы — только в свою очередь (ёмкость кольца), а не сканом
		if goal_b != null and bld == goal_b and not _goal_dosed(st, goal_b) \
				and not _goal_turn(sid, st, lead, cpos, goal_b):
			bld = null
		if bld == null and goal_b != null and _goal_turn(sid, st, lead, cpos, goal_b):
			bld = goal_b
			goal_engages += 1
		if bld != null:
			st["bld"] = bld
			st["clear"] = 0
			st["wait"] = AM_RESUME_GAP
			st["leash"] = AM_ASSIST_LEASH
			if hold == Vector3.INF:
				st["hold"] = cpos
			if not bool(st["fighting"]):
				st["fighting"] = true
				engagements += 1
				bld_engages += 1
				_pace_reset(sid)
			var now_b: int = Unit.game_ms()
			if now_b - int(st.get("bld_t", -100000)) > 3000:
				st["bld_t"] = now_b
				for u in alive:
					if (u as Unit).attack_target != bld:
						_enqueue(u as Unit, sid, OQ_ATTACK, bld, true, null)
				GameManager.squad_note_order(sid, GameManager.ORDER_ATTACK, bld.global_position, bld)
			return
		st.erase("bld")
	# Скана не было, а отряд дерётся — решение «зачищено» ждёт скана: иначе
	# такт без скана выводил бы отряд из боя, пока бойцы ещё рубятся
	if not do_scan and bool(st["fighting"]):
		return
	# ── КТО-ТО ЕЩЁ РУБИТСЯ — НЕ ЗАЧИЩЕНО (29.10.2026) ─────────────────────
	# Скан идёт от ЦЕНТРА отряда на 1.15 дальности + 2 м и не видит врага у
	# передней кромки строя: командир объявлял «зачищено» при живой первой
	# волне, _resume_march слал command_move всем (цели сброшены, разметка
	# переехала), бойцы отходили от врага в упор и тут же брали его снова
	# (qa_no_retreat A-deep: откат 4.5 м, 52 эпизода «от врага»). Отряд
	# выходит из боя, когда ни у кого нет живой цели
	if bool(st["fighting"]) and _any_engaged(alive):
		st["clear"] = 0
		st["wait"] = AM_RESUME_GAP
		# ── РАЗОРВАННЫЙ ОТРЯД СТРЕЛКОВ ПОДТЯГИВАЕТСЯ (ТЗ 05.11.2026, п. 2б) ──
		# Скан идёт от МЕДИАНЫ отряда на 1.15 дальности + 2 м: у отряда,
		# разорванного маршем/обходом, медиана лежит между кучами, врага скан
		# не видит, а ветка «кто-то ещё рубится» возвращала такт — стрелки
		# второй кучи стояли IDLE вне дальности весь бой (лог партии: отряд 171,
		# 10 IDLE в 39 м от 9 стреляющих). Цель отряда берётся у стреляющего
		if _OptSC.am_archer_regroup and lead.is_combatant() and _ranged(lead):
			var ef: Unit = _engaged_foe(alive)
			if ef != null and _flee_skip(st, lead, cpos, ef):
				ef = null
			if ef != null:
				_archers_close_in(sid, st, alive, ef.squad_id, ef)
		return
	# Врага в досягаемости нет — место стычки больше ничего не держит
	st["hold"] = Vector3.INF
	st["leash"] = AM_LEASH

	# ── 3. ВРАГА НЕТ. ЗАЧИЩЕНО ЛИ? ─────────────────────────────────────────
	st["clear"] = int(st["clear"]) + 1
	if int(st["clear"]) < AM_CLEAR_TICKS:
		return
	var wait: float = float(st["wait"]) - AM_TICK_SEC
	st["wait"] = wait
	if wait > 0.0:
		return

	# ── 4. ДОШЛИ? ──────────────────────────────────────────────────────────
	var dest: Vector3 = st["dest"]
	var fought: bool = bool(st["fighting"])
	# Стрелки, поднятые ДОЗОРОМ (точки приказа уже нет — режим взведён «где
	# стою»), после боя остаются на рубеже стрельбы. Под обычным [A] точка
	# игрока в силе: унесённый дальше AM_PASSED_MAX возвращается к ней
	# (ТЗ 17.11.2026, qa_tz1111 B6/B7)
	if fought and bool(st.get("sup_stay", false)):
		st.erase("sup_stay")
		dest = cpos
		st["dest"] = cpos
	# ── ГРУППА ПРИБЫВАЕТ ЦЕЛИКОМ (ТЗ 23.10.2026, к am_own_dest) ──────────────
	# У каждого отряда своя точка, и первый дошедший снимал режим раньше
	# соседей: дальше обычные правила (ответ на обстрел) уводили его за
	# стрелками во фланге (qa_attack_move_vector_test A3: увод 25 м). Дошедший
	# смыкается и ЖДЁТ в режиме [A] (сектор марша, поводок), пока не дойдут
	# все отряды клика, — тогда режим снимается со всех разом
	# ── ПРИБЫВШИЙ НЕ ВОЗВРАЩАЕТСЯ В ТОЧКУ ПОСЛЕ БОЯ (29.10.2026) ────────────
	# Отряд, дошедший и ждущий группу, после стычки оказывался дальше
	# AM_ARRIVE от точки и шёл в неё маршем назад (_resume_march к старой
	# разметке). Приказ уже исполнен: строй собирается там, где кончился бой,
	# разметка едет за ним (squad_close_ranks с перецентровкой)
	# ── ПРОШЁЛ СВОЮ ТОЧКУ — ТОЖЕ ДОШЁЛ (ТЗ 31.10.2026) ─────────────────────
	# Стычка уносит отряд вперёд за его место в строю группы (задний эшелон
	# глубокого строя рубится в первой линии): марш к точке был бы маршем
	# НАЗАД. Отряд строится там, где кончился бой
	var passed: bool = false
	if _OptSC.am_no_reform and fought:
		var md0: Variant = st.get("mdir")
		if md0 != null:
			passed = (dest.x - cpos.x) * (md0 as Vector2).x + (dest.z - cpos.z) * (md0 as Vector2).y <= 0.0
			# «Прошёл точку» — это проскочил её в бою на шаг-другой, а не унесён
			# на полкарты вбок: отряд, которого стычка увела дальше AM_PASSED_MAX
			# от точки (всадники после прорыва — 80 м, лучники — 30 м), считался
			# дошедшим и оставался стоять там, где кончился бой (ТЗ 17.11.2026,
			# qa_tz1111 B6/B7). Такой возвращается к своей точке маршем с боем
			if passed and _OptSC.am_passed_near and cpos.distance_to(dest) > AM_PASSED_MAX:
				passed = false
				passed_far += 1
	if _OptSC.am_own_dest and (bool(st.get("arrived", false)) or cpos.distance_to(dest) <= AM_ARRIVE or passed):
		st["fighting"] = false
		# ── ПОСЛЕ БОЯ — К ИСХОДНОЙ ТОЧКЕ, ЕСЛИ ОНА ВПЕРЕДИ (ТЗ 05.11.2026, п. 2а) ──
		# Дошедший и ждущий группу отряд разворачивался на угрозу соседям
		# (сектор/помощь/бой позади) и после победы оставался там, где кончился
		# бой, — в 12-14 м НЕ ДОХОДЯ до своей точки (qa_am_resume near=1). Правило
		# 29.10/31.10 «строимся по месту боя» писано против марша НАЗАД; точка
		# впереди по курсу приказа — это марш вперёд, и отряд возвращается к ней
		if fought and _OptSC.am_return_forward and bool(st.get("arrived", false)) \
				and (_short_of_dest(st, cpos, dest) \
					or (_OptSC.am_passed_near and cpos.distance_to(dest) > AM_PASSED_MAX)):
			st["arrived"] = false
			GameManager.am_marching[sid] = dest
			returns_fwd += 1
			resumes += 1
			_resume_march(sid, alive, dest, bool(st["run"]))
			return
		if not bool(st.get("arrived", false)):
			st["arrived"] = true
			GameManager.am_marching.erase(sid)
			_pace_reset(sid)
			GameManager.squad_close_ranks(sid, fought)
		elif fought:
			_pace_reset(sid)
			GameManager.squad_close_ranks(sid, true)
		var grp_a: int = int(st.get("grp", 0))
		# Цель группы жива — дошедший ждёт строем своей очереди к стене
		if _OptSC.am_building_goal and _goal_of(st) != null:
			return
		if not _group_arrived(grp_a):
			return
		for sid_g in _am.keys():
			if int((_am[sid_g] as Dictionary).get("grp", -1)) == grp_a:
				GameManager.squad_clear_order(int(sid_g))
				cancel_squad(int(sid_g))
				_watch_arm(int(sid_g))
		return
	if cpos.distance_to(dest) <= AM_ARRIVE or passed:
		# ПРИБЫЛИ — СМЫКАЕМ СТРОЙ И СНИМАЕМ РЕЖИМ. Смыкание, а не новая
		# разметка: разметка отряда не стиралась на время боя (её только
		# блокировали), и close_ranks вернёт выживших ровно в ту форму, в
		# которой отряд выходил, — это и есть заказанное «перестраиваются
		# точно в ту формацию». После боя — по месту боя (force), не назад
		_pace_reset(sid)
		GameManager.am_marching.erase(sid)
		GameManager.squad_close_ranks(sid, fought)
		GameManager.squad_clear_order(sid)
		cancel_squad(sid)
		_watch_arm(sid)
		return

	# ── 5. НЕ ДОШЛИ — ПРОДОЛЖАЕМ МАРШ ──────────────────────────────────────
	# Только если отряд действительно ДРАЛСЯ: иначе командир слал бы приказ
	# на марш каждые 0.3 с всю дорогу, а каждый command_move будит бойца,
	# метит позу грязной и отнимает у него сон (см. CLAUDE.md, «цена костыля
	# была не там, где её мерили»: 175 FPS против 134 на 2010 юнитах)
	if not bool(st["fighting"]):
		_keep_column(sid, alive, cpos, dest, bool(st["run"]))
		return
	st["fighting"] = false
	resumes += 1
	_resume_march(sid, alive, dest, bool(st["run"]))

## Точка впереди отряда по курсу приказа дальше AM_RETURN_AHEAD (и сам отряд не
## у неё) — бой унёс отряд назад, к точке надо вернуться (ручка am_return_forward)
const AM_RETURN_AHEAD := 6.0
var returns_fwd: int = 0
func _short_of_dest(st: Dictionary, cpos: Vector3, dest: Vector3) -> bool:
	var c0: Variant = st.get("course0")
	if c0 == null or cpos.distance_to(dest) <= AM_ARRIVE * 2.0:
		return false
	return (dest.x - cpos.x) * (c0 as Vector2).x + (dest.z - cpos.z) * (c0 as Vector2).y > AM_RETURN_AHEAD

## ── СЕКТОР МАРША (ТЗ 22.10.2026, скриншот 15:54) ──────────────────────────
## Армия в [A] на юг раскалывалась: правое крыло сворачивало на 90° за
## одиночкой на фланге — скан, удар издали и угроза группы брали любого
## врага вокруг. Теперь берётся только враг в секторе ±60° по ходу к точке
## приказа или вплотную (AM_SIDE_CONTACT); у самой точки сектора нет
const AM_CONE_COS := 0.5
## «Кто ударил» издали (стрелок) разворачивает отряд в [A] только из
## сектора ±45°: у каждого отряда своя точка, ход крайнего — прямо вперёд, и
## стрелки во фланге на 50-60° уводили его вбок (qa_attack_move_vector_test A3)
const AM_HIT_CONE_COS := 0.7
const AM_SIDE_CONTACT := 6.0
var cone_skips: int = 0
var archer_standoffs: int = 0

## Угроза отряду, идущему [A], — в секторе его марша? (контратака на обстрел
## GameManager.squad_counter_charge спрашивает: иначе стрелки с фланга
## уводили отряд вбок мимо командира). Не в [A] — да
func threat_in_cone(sid: int, foe: Node3D) -> bool:
	var e: Variant = _am.get(sid)
	if e == null or foe == null:
		return true
	var c2: Vector2 = GameManager.squad_centre_xz(sid)
	if c2.x == INF:
		return true
	return _in_march_cone(e, Vector3(c2.x, 0.0, c2.y), foe, AM_HIT_CONE_COS)

func _in_march_cone(st: Dictionary, cpos: Vector3, foe: Node3D, cos_min: float = AM_CONE_COS) -> bool:
	if not _OptSC.am_march_cone or foe == null:
		return true
	var dest: Vector3 = st["dest"]
	var cx: float = dest.x - cpos.x
	var cz: float = dest.z - cpos.z
	var cl: float = sqrt(cx * cx + cz * cz)
	if cl < AM_ARRIVE * 2.0:
		# Дошедший и ждущий группу держит сектор ПОСЛЕДНЕГО хода, а не
		# «без сектора»: иначе стрелки во фланге уводили его вбок (A3)
		# (и подходящий к своей точке тоже: у каждого отряда она своя, и
		# крайний отряд у неё — у стрелков во фланге, а не в центре группы)
		var md: Variant = st.get("mdir")
		if md == null:
			return true
		cx = (md as Vector2).x
		cz = (md as Vector2).y
		cl = 1.0
	elif _OptSC.am_own_dest:
		st["mdir"] = Vector2(cx / cl, cz / cl)
	var fp: Vector3 = foe.global_position
	var fx: float = fp.x - cpos.x
	var fz: float = fp.z - cpos.z
	var fl: float = sqrt(fx * fx + fz * fz)
	if fl <= AM_SIDE_CONTACT:
		# Бегущий в панике «вплотную» не угроза: за ним отряд не
		# разворачивается (ТЗ 29.10.2026, п. 4); рубят его бойцы сами
		if not (_OptSC.am_cone_memory and foe is Unit and (foe as Unit).is_panicked()):
			return true
	if (cx * fx + cz * fz) / (cl * fl) >= cos_min:
		return true
	cone_skips += 1
	return false

## Сосед по группе уже рубится с НАСТОЯЩИМ отрядом врага рядом — помочь ему
## можно и вне сектора: отряд, прошедший мимо свалки, иначе уходил к точке и
## бросал своих (qa_monk_support_positioning: половина пехоты в 15-20 м от
## боя). Одиночку и мелочь на фланге сектор по-прежнему отсекает
const GROUP_FIGHT_MIN := 6
const GROUP_FIGHT_R := 30.0
func _group_fight_near(foe: Node3D, cpos: Vector3, r: float = GROUP_FIGHT_R) -> bool:
	var fu := foe as Unit
	if fu == null or fu.squad_id <= 0:
		return false
	var fp: Vector3 = fu.global_position
	if Vector2(fp.x - cpos.x, fp.z - cpos.z).length() > r:
		return false
	var sq: Variant = GameManager.squads.get(fu.squad_id)
	if sq == null:
		return false
	var n := 0
	for m in ((sq as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			n += 1
			if n >= GROUP_FIGHT_MIN:
				return true
	return false

## ── АРМИЯ НЕ УБЕГАЕТ ОТ СВОЕЙ СВАЛКИ (ТЗ 04.11.2026, ручка am_rear_assist) ──
## Стенд qa_am_army: 20 отрядов одним [A], заслон орды уже фронта армии —
## три фланговых отряда прошли мимо, дошли до своих точек в 55 м за боем и
## простояли там всю рубку (сектор марша смотрит вперёд, а бой своих — за
## спиной дальше GROUP_FIGHT_R). Жалоба ТЗ: «армия идёт единой массой».
## Бой группы ПОЗАДИ по ходу марша (не сбоку — сбоку это волна мимо, 30.10)
## в пределах габарита группы — отряд разворачивается к своим
const REAR_FIGHT_COS := -0.2
func _rear_fight(st: Dictionary, grp: int, cpos: Vector3, foe: Node3D) -> bool:
	if not _OptSC.am_rear_assist or not _group_fight_near(foe, cpos, maxf(GROUP_FIGHT_R, _group_span(grp) * 2.0 + 20.0)):
		return false
	var md: Variant = st.get("mdir")
	if md == null:
		return false
	var fp: Vector3 = foe.global_position
	var f2 := Vector2(fp.x - cpos.x, fp.z - cpos.z)
	if f2.length() < 0.5:
		return true
	if f2.normalized().dot(md as Vector2) > REAR_FIGHT_COS:
		return false
	rear_assists += 1
	return true
var rear_assists: int = 0

## ── ПОСТРОЙКИ ПО ХОДУ ─────────────────────────────────────────────────────
## Радиус от центра отряда до СТЕНЫ постройки, в котором [A] её сносит
const AM_BLD_R := 12.0
const AM_BLD_R_WIDE := 20.0
const AM_BLD_SIDE_WIDE := 14.0
var bld_engages: int = 0
var _bld_list: Array = []
var _bld_list_f: int = -1
var _bld_list_fac: int = -1

func _enemy_buildings(fac: int) -> Array:
	var f: int = Engine.get_physics_frames()
	if f == _bld_list_f and fac == _bld_list_fac:
		return _bld_list
	_bld_list_f = f
	_bld_list_fac = fac
	_bld_list = []
	for g in Constants.enemy_building_groups(fac):
		for n in get_tree().get_nodes_in_group(String(g)):
			if n == null or not is_instance_valid(n) or not (n is Building):
				continue
			var b := n as Building
			# Как условие победы: не рудники, не пни, не руины
			if b.is_dead() or b is Mine or String(b.building_id) == "troll_lair" \
					or b.is_in_group("ruins"):
				continue
			_bld_list.append(b)
	return _bld_list

func _scan_building(st: Dictionary, lead: Unit, cpos: Vector3) -> Building:
	var best: Building = null
	var bd: float = INF
	for n in _enemy_buildings(lead.faction):
		var b := n as Building
		if b == null or not is_instance_valid(b) or b.is_dead():
			continue
		var bp: Vector3 = b.global_position
		var half: float = maxf(b.build_size.x, b.build_size.z) * 0.5
		var d: float = Vector2(bp.x - cpos.x, bp.z - cpos.z).length() - half
		# Стрелки замечают постройку с дальности лука и в любую сторону от хода
		# (ТЗ 17.11.2026: «идут и расстреливают всё в округе»); прежде — с 12 м
		# и в секторе марша, то есть уже под огнём чужой башни
		var ranged: bool = _OptSC.am_archer_bld_range and _ranged(lead)
		# ТЗ 21.11.2026 вечер (am_bld_wide): рукопашные под [A] шли мимо красных
		# построек в 13-20 м сбоку — замечаем с AM_BLD_R_WIDE, вбок — с AM_BLD_SIDE_WIDE
		var mr: float = AM_BLD_R_WIDE if _OptSC.am_bld_wide else AM_BLD_R
		var side_r: float = AM_BLD_SIDE_WIDE if _OptSC.am_bld_wide else AM_SIDE_CONTACT
		if d > (maxf(mr, lead.attack_range * 0.95) if ranged else mr) or d >= bd:
			continue
		if not ranged and d > side_r and not _in_march_cone(st, cpos, b):
			continue
		bd = d
		best = b
	return best

## ── ЦЕЛЬ ГРУППЫ [A]: ПОСТРОЙКА ПОД КУРСОРОМ (ТЗ 14.11.2026, узел 3) ──────
## [A] по постройке — марш с боем к точке перед стеной (SelectionManager.
## _am_goal_dest), а постройка — цель всей группы клика. Пока до стены далеко,
## отряды идут маршем ядра (бойцы не тикают в GDScript), скан — отрядный, как у
## любого [A]; враг по дороге — бой обычным порядком. У стены бьют ПОРЦИЕЙ:
## рукопашных отрядов на постройке не больше, чем вмещает кольцо в два ряда
## (_goal_cap), остальные встают строем на своих местах и ждут (дремлют — это
## и есть экономия: прежде 1300 бойцов с целью-стеной гоняли полный автомат
## боя за кольцом). Выбыл отряд порции — его место берёт ближайший из ждущих.
## Стрелки бьют с дальности без очереди. Ручка perf_config.am_building_goal
## Рукопашный отряд берёт цель группы ближе этого от центра до стены, м
const GOAL_ENGAGE_R := 16.0
## Ждущий (дошедший) отряд группы встаёт в порцию не дальше этого от стены, м
const GOAL_WAIT_R := 90.0
## Кольцо у стены: интервал бойца и число рядов, на которые считается ёмкость
const GOAL_RING_STEP := 0.75
const GOAL_RING_ROWS := 2
## Штат отряда для счёта ёмкости (отряды 30, ТЗ 11.11)
const GOAL_SQUAD_MEN := 30.0
var goal_engages: int = 0

func set_group_goal(sm: Node, b: Building) -> void:
	if b == null or not is_instance_valid(b):
		return
	for sid in _selected_squads(sm):
		var e: Variant = _am.get(int(sid))
		if e == null:
			continue
		(e as Dictionary)["goal"] = b
		GameManager.squad_note_order(int(sid), GameManager.ORDER_ATTACK, b.global_position, b)

## Живая цель группы записи или null (мёртвую снимает)
func _goal_of(st: Dictionary) -> Building:
	var g: Variant = st.get("goal")
	if g == null:
		return null
	if not is_instance_valid(g) or (g as Building).is_dead():
		st.erase("goal")
		return null
	return g as Building

func _goal_half(b: Building) -> float:
	return maxf(b.build_size.x, b.build_size.z) * 0.5

## Сколько рукопашных отрядов вмещает кольцо постройки
func _goal_cap(b: Building) -> int:
	var half: float = _goal_half(b)
	var men: float = 0.0
	for r in range(GOAL_RING_ROWS):
		men += TAU * (half + 1.0 + float(r) * GOAL_RING_STEP) / GOAL_RING_STEP
	return maxi(1, int(ceil(men / GOAL_SQUAD_MEN)))

## Рукопашный отряд в порции у стены?
func _goal_dosed(st: Dictionary, b: Building) -> bool:
	var rb: Variant = st.get("bld")
	return rb != null and is_instance_valid(rb) and rb == b

## Вправе ли отряд взять цель группы сейчас (дальность, ёмкость, очередь)
func _goal_turn(sid: int, st: Dictionary, lead: Unit, cpos: Vector3, b: Building) -> bool:
	var bp: Vector3 = b.global_position
	var half: float = _goal_half(b)
	var dw: float = Vector2(bp.x - cpos.x, bp.z - cpos.z).length() - half
	if _ranged(lead):
		# Стрелки — с дальности, без очереди: кольцо им не нужно; дошедший и
		# ждущий отряд стрелков подходит на дальность сам (приказ форсированный)
		return dw <= lead.attack_range + 2.0 			or (bool(st.get("arrived", false)) and dw <= GOAL_WAIT_R)
	var arrived: bool = bool(st.get("arrived", false))
	if dw > GOAL_ENGAGE_R and not (arrived and dw <= GOAL_WAIT_R):
		return false
	var grp: int = int(st.get("grp", 0))
	var dosed := 0
	var best_sid: int = -1
	var best_d: float = INF
	for s2 in _am.keys():
		var e2: Dictionary = _am[s2]
		if int(e2.get("grp", -1)) != grp or e2.get("goal") != b:
			continue
		if _goal_dosed(e2, b):
			dosed += 1
			continue
		var sq2: Variant = GameManager.squads.get(int(s2))
		if sq2 == null:
			continue
		var l2: Unit = _first_alive(sq2 as Dictionary)
		if l2 == null or _ranged(l2) or not l2.is_combatant():
			continue
		var c2: Vector2 = GameManager.squad_centre_xz(int(s2))
		if c2 == Vector2.INF:
			continue
		var d2: float = Vector2(bp.x - c2.x, bp.z - c2.y).length() - half
		if d2 > GOAL_ENGAGE_R and not (bool(e2.get("arrived", false)) and d2 <= GOAL_WAIT_R):
			continue
		if d2 < best_d:
			best_d = d2
			best_sid = int(s2)
	if dosed >= _goal_cap(b):
		return false
	return best_sid == sid

func _first_alive(sq: Dictionary) -> Unit:
	for m in (sq["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			return m as Unit
	return null

## ── ОТРЯД ПОДДЕРЖКИ В [A] (монахи) ────────────────────────────────────────
## Группа дерётся (угроза группы свежая) — отряд встаёт там, где он есть
## (за спинами: он идёт последним эшелоном), монах сам лечит из тыла
## (Monk._walk_to_patient встаёт со стороны, противоположной врагу).
## Угроза снята — марш продолжается вместе со всеми
const SUPPORT_THREAT_MS := 2500
## Не ближе этого к угрозе группы, м (ТЗ: «5-8 м за ближайшим боевым отрядом»
## — линия рубки сама в 1-2 м от врага)
const SUPPORT_KEEP := 9.0
var support_holds: int = 0

func _support_tick(sid: int, st: Dictionary, alive: Array, cpos: Vector3) -> void:
	var th: Variant = _grp_threat.get(int(st.get("grp", 0)))
	var hot: bool = th != null and Unit.game_ms() - int((th as Dictionary)["t"]) < SUPPORT_THREAT_MS
	if hot:
		# Тыловая дистанция: от угрозы группы не ближе SUPPORT_KEEP — отряд
		# поддержки встаёт (или отходит) на неё за спинами дерущихся
		var foe_raw: Variant = (th as Dictionary).get("foe")
		var back := Vector3.ZERO
		if typeof(foe_raw) == TYPE_OBJECT and is_instance_valid(foe_raw):
			var fp: Vector3 = (foe_raw as Node3D).global_position
			var away := Vector3(cpos.x - fp.x, 0.0, cpos.z - fp.z)
			var dl: float = away.length()
			if dl < SUPPORT_KEEP - 1.0:
				away = away / dl if dl > 0.1 else Vector3(0, 0, -1)
				back = away * (SUPPORT_KEEP - dl)
		if not bool(st["fighting"]) or back != Vector3.ZERO:
			var now_h: int = Unit.game_ms()
			if not bool(st["fighting"]) or now_h - int(st.get("keep_t", 0)) > 1500:
				st["keep_t"] = now_h
				if not bool(st["fighting"]):
					st["fighting"] = true
					support_holds += 1
				_drop_orders(sid)
				for u in alive:
					var un := u as Unit
					_enqueue(un, sid, OQ_MOVE, GameManager.land_target(un.global_position + back), Vector3.ZERO, false)
		return
	if bool(st["fighting"]):
		st["fighting"] = false
		resumes += 1
		_resume_march(sid, alive, st["dest"], bool(st["run"]))
		return
	var dest: Vector3 = st["dest"]
	if cpos.distance_to(dest) <= AM_ARRIVE:
		_pace_reset(sid)
		GameManager.squad_clear_order(sid)
		cancel_squad(sid)
		return
	_keep_column(sid, alive, cpos, dest, bool(st["run"]))

## ── МАРШ [A] НЕ ЗАМИРАЕТ НА ПОЛПУТИ (ТЗ 05.11.2026, п. 2а, ручка am_stall_resume) ──
## Марш заново командир раздавал только «потерянным» (пост дальше разброса +
## LOST_SLACK от точки) и оторванным от центра. Боец, кончивший СВОЙ бой
## (перехват радаром/заслоном, подтягивание к схватке squad_join_fight —
## приказ forced снимает _march_pending), встаёт «где стоит» (_hold_loose:
## пост = здесь). Встал так весь отряд ближе 18 м от точки — не потерян, не
## оторван, командир «не дрался» — и [A] висел у недошедшего отряда вечно.
## Сторож: центр за AM_STALL_MS не приблизился к точке на AM_STALL_GAIN, а
## половина отряда стоит — марш заново тем же _resume_march (точка позади —
## отряд строится на месте и считается дошедшим)
const AM_STALL_MS := 4000
const AM_STALL_GAIN := 1.0
var stall_resumes: int = 0

func _stall_check(sid: int, e: Dictionary, alive: Array, dist: float) -> bool:
	var now: int = Unit.game_ms()
	var best: Variant = e.get("prog_d")
	if best == null or dist < float(best) - AM_STALL_GAIN:
		e["prog_d"] = dist
		e["prog_t"] = now
		if best != null:
			e.erase("stall_n")
		return false
	if now - int(e.get("prog_t", now)) < AM_STALL_MS or _has_pending(sid):
		return false
	var idle := 0
	for u in alive:
		if (u as Unit).state == Unit.State.IDLE:
			idle += 1
	e["prog_d"] = dist
	e["prog_t"] = now
	if idle * 2 < alive.size():
		return false
	stall_resumes += 1
	return true

## ── НЕДОСТИЖИМАЯ ТОЧКА [A] (ТЗ 22.11.2026, ручка am_lost_fit) ──────────────
## Точка за кромкой карты (или в непроходимом) — места бойцов зажаты в
## стороне от неё: «потерянные» переиздавались каждые LOST_GAP_MS, застой —
## каждые AM_STALL_MS, вечно (красные у рудника под кромкой: 600 приказов за
## 30 с на отряд). После AM_LOST_FIT_N переизданий подряд (key — "lost_n" или
## "stall_n") точкой становится середина мест отряда, если она дальше
## AM_ARRIVE от прежней: туда отряд дойти может. true — точка заменена
const AM_LOST_FIT_N := 2
var lost_fits: int = 0
func _lost_fit(sid: int, e: Dictionary, dest: Vector3, key: String) -> bool:
	if not _OptSC.am_lost_fit:
		return false
	var n: int = int(e.get(key, 0)) + 1
	e[key] = n
	if n <= AM_LOST_FIT_N:
		return false
	var pc: Vector3 = _posts_centre(sid, Vector3.INF)
	if pc.x == INF or Vector2(pc.x - dest.x, pc.z - dest.z).length() <= AM_ARRIVE:
		return false
	e[key] = 0
	e["dest"] = pc
	e.erase("prog_d")
	if GameManager.am_marching.has(sid):
		GameManager.am_marching[sid] = pc
	lost_fits += 1
	return true

## Колонна на марше: «потерянным» — марш заново (одним разбором мест на весь
## отряд), растянутой — темп. O(n) на такт отряда, без сканов
func _keep_column(sid: int, alive: Array, cpos: Vector3, dest: Vector3, run: bool) -> void:
	var course: Vector3 = dest - cpos
	course.y = 0.0
	var dist: float = course.length()
	if dist < 0.5:
		return
	course /= dist
	# КУРС — ПО ФАКТИЧЕСКОМУ ХОДУ ЦЕНТРА, а не «на цель»: дорога огибает лес
	# и ведёт к броду, и ось «на цель» сжимала просвет колонны вдвое
	var e0: Variant = _am.get(sid)
	if e0 != null:
		var lastc: Variant = (e0 as Dictionary).get("lastc")
		(e0 as Dictionary)["lastc"] = cpos
		if lastc != null:
			var mv: Vector3 = cpos - (lastc as Vector3)
			mv.y = 0.0
			if mv.length() > 0.2:
				course = mv.normalized()
	if _OptSC.am_stall_resume and e0 != null and _stall_check(sid, e0 as Dictionary, alive, dist):
		_pace_reset(sid)
		# Точка позади по курсу приказа — отряд её прошёл: строится на месте
		# (правило 31.10.2026 «армия только вперёд»), а не марширует назад
		var c0s: Variant = (e0 as Dictionary).get("course0")
		if c0s != null and (dest.x - cpos.x) * (c0s as Vector2).x \
				+ (dest.z - cpos.z) * (c0s as Vector2).y <= AM_REGROUP_AHEAD:
			(e0 as Dictionary)["arrived"] = true
			GameManager.am_marching.erase(sid)
			passed_dest += 1
			GameManager.squad_close_ranks(sid, true)
			return
		if _lost_fit(sid, e0 as Dictionary, dest, "stall_n"):
			return
		_resume_march(sid, alive, dest, run)
		return
	var spread: float = sqrt(float(alive.size())) * 0.8
	var lost := false
	var behind := false
	for u in alive:
		var un := u as Unit
		if un.state == Unit.State.ATTACKING or un.retreating or un._panicked:
			continue
		var pp: Vector3 = un.post_pos
		if Vector2(pp.x - dest.x, pp.z - dest.z).length() > spread + LOST_SLACK:
			lost = true
			break
		var rel: Vector3 = un.global_position - cpos
		if rel.x * course.x + rel.z * course.z < -_pace_behind():
			behind = true
	# Не чаще раза в LOST_GAP_MS на отряд: пост, сдвинутый от точки (вода,
	# фундамент, занятое место), иначе переиздавал бы марш каждый такт
	var now: int = Unit.game_ms()
	var e: Variant = _am.get(sid)
	var lost_raw: bool = lost
	if lost and e != null and now - int((e as Dictionary).get("lost_t", -100000)) < LOST_GAP_MS:
		lost = false
	if lost and _has_pending(sid):
		lost = false
	if lost:
		(e as Dictionary)["lost_t"] = now
		lost_reissued += 1
		_pace_reset(sid)
		if _lost_fit(sid, e as Dictionary, dest, "lost_n"):
			return
		_resume_march(sid, alive, dest, run)
		return
	elif e != null and _OptSC.am_lost_fit and not lost_raw:
		(e as Dictionary).erase("lost_n")
	# ПРОСВЕТ ВДОЛЬ ХОДА: идущие бойцы раскладываются по оси курса, ищется
	# наибольший разрыв между соседями. Шире PACE_GAP — все впереди него идут
	# на PACE_SLOW, позади — на PACE_FAST, пока колонна не сомкнётся. Мерить
	# от медианы мало: голова и хвост по ±3.5 м от неё с просветом 7 м между
	# собой медиане «не видны» (замер qa_campaign, куски отрядов 68/69)
	var idx: Array = []
	var along := PackedFloat32Array()
	along.resize(alive.size())
	for i in range(alive.size()):
		var un3 := alive[i] as Unit
		var rel3: Vector3 = un3.global_position - cpos
		along[i] = rel3.x * course.x + rel3.z * course.z
		if un3.state == Unit.State.MOVING:
			idx.append(i)
	idx.sort_custom(func(x, y): return along[int(x)] < along[int(y)])
	var gap := 0.0
	var split := INF
	for k in range(1, idx.size()):
		var g: float = along[int(idx[k])] - along[int(idx[k - 1])]
		if g > gap:
			gap = g
			split = along[int(idx[k])]
	# ВОЗВРАТ В КОЛОННУ: боец дальше REJOIN_M от центра на марше идёт СВОЕЙ
	# дорогой (обход с другой стороны рощи, выход из барака за стеной). Тот же
	# приказ заново пересобирает дорогу от его точки с присоединением к дороге
	# отряда (GameManager.squad_leg). Не чаще REJOIN_GAP_MS на бойца
	var now_r: int = Unit.game_ms()
	# Порог — по длине отряда: колонна в узкости (брод, проход в лесу) законно
	# вытягивается, и возвращать её середину значило бы пересобирать дороги
	# всем подряд (замер: +A*, рывки у брода)
	var rejoin_r: float = REJOIN_M + 0.2 * float(alive.size())
	for u4 in alive:
		var un4 := u4 as Unit
		if un4.state == Unit.State.ATTACKING or un4.retreating or un4._panicked:
			continue
		var r4: Vector3 = un4.global_position - cpos
		if Vector2(r4.x, r4.z).length() <= rejoin_r:
			continue
		# Ушедший ВПЕРЁД колонны назад не идёт — его догонят (темп колонны);
		# пост позади бойца тоже не зовёт его назад
		if _OptSC.am_no_reform and (r4.x * course.x + r4.z * course.z > 0.0
				or (un4.post_pos.x - un4.global_position.x) * course.x
				+ (un4.post_pos.z - un4.global_position.z) * course.z < 0.0):
			continue
		if now_r - int(un4.get_meta("am_rejoin", -100000)) < REJOIN_GAP_MS:
			continue
		un4.set_meta("am_rejoin", now_r)
		var pp4: Vector3 = un4.post_pos
		pp4.y = 0.0
		_enqueue(un4, sid, OQ_MOVE, pp4, course, run)
		rejoins += 1
	var paced: bool = gap > PACE_GAP or behind
	for i2 in range(alive.size()):
		var un2 := alive[i2] as Unit
		var want := 1.0
		if paced and un2.state == Unit.State.MOVING:
			if gap > PACE_GAP:
				want = PACE_SLOW if along[i2] >= split else _pace_fast()
			elif along[i2] > PACE_AHEAD:
				want = PACE_SLOW
			elif along[i2] < -_pace_behind():
				want = _pace_fast()
		if un2.pace_mult != want:
			un2.pace_mult = want
		un2._pace_until_ms = (now_r + Unit.PACE_TTL_MS) if want != 1.0 else 0

## Интервал следующего скана по состоянию отряда, с разбросом ×(1±JITTER)
func _scan_interval_ms(st: Dictionary, lead: Unit, found: bool) -> int:
	var base: int = SCAN_MARCH_MS
	if found or bool(st["fighting"]):
		base = SCAN_COMBAT_MS
	elif lead.state != Unit.State.MOVING:
		base = SCAN_IDLE_MS
	return int(float(base) * _rng.randf_range(1.0 - SCAN_JITTER, 1.0 + SCAN_JITTER))

## Номер клика [A] (см. attack_move) и кэш раскладки фронта на группу:
## grp → {"t": мс, "pairs": {sid: чужой sid}}. Раскладка одна на группу за
## такт, а не своя у каждого отряда: иначе соседи считали бы её по разным
## моментам и могли бы взять одного противника
var _group_seq: int = 0
var _grp_pairs: Dictionary = {}
## Стендам: сколько раз отряд получил цель раскладкой фронта
var front_assigns: int = 0

func _front_target(sid: int, st: Dictionary, cpos: Vector3, foe: Node3D) -> int:
	var fu := foe as Unit
	var fallback: int = fu.squad_id if fu != null else 0
	var grp: int = int(st.get("grp", 0))
	var now: int = Unit.game_ms()
	var cache: Variant = _grp_pairs.get(grp)
	if cache == null or now - int((cache as Dictionary)["t"]) > int(AM_TICK_SEC * 1000.0):
		var sids: Array = []
		for k in _am.keys():
			if int((_am[k] as Dictionary).get("grp", -1)) == grp:
				sids.append(int(k))
		# Радиус — габарит группы плюс досягаемость: чужая линия перед
		# крайним отрядом тоже обязана попасть в раскладку
		var mid := Vector3.ZERO
		var n := 0
		for s in sids:
			var c: Vector2 = GameManager.squad_centre_xz(int(s))
			if c != Vector2.INF:
				mid += Vector3(c.x, 0.0, c.y)
				n += 1
		if n == 0:
			return fallback
		mid /= float(n)
		var span := 0.0
		for s2 in sids:
			var c2: Vector2 = GameManager.squad_centre_xz(int(s2))
			if c2 != Vector2.INF:
				span = maxf(span, Vector2(c2.x - mid.x, c2.y - mid.z).length())
		var lead: Unit = null
		var sq: Variant = GameManager.squads.get(sid)
		if sq != null:
			for m in (sq as Dictionary)["members"]:
				if m != null and is_instance_valid(m):
					lead = m
					break
		var reach: float = _scan_radius(lead) if lead != null else 10.0
		# ТЗ 21.11.2026 вечер: сторона — ОТРЯДА, а не игрока. Командир [A] теперь
		# ведёт и красный штаб (red_hq_simple), и орду (horde_hq_simple); с
		# жёстким FACTION_PLAYER «чужими» для красного отряда были СВОИ красные —
		# раскладка выдавала ему свой же отряд, и красные рубили и расстреливали
		# друг друга (сейв «qwerty»: ~200 лучников и до 140 копейщиков с целью-своим)
		var pairs: Dictionary = GameManager.front_pairs(sids, mid, span + reach + 6.0,
			lead.faction if lead != null else Constants.FACTION_PLAYER)
		cache = {"t": now, "pairs": pairs}
		_grp_pairs[grp] = cache
	var got: Variant = ((cache as Dictionary)["pairs"] as Dictionary).get(sid)
	if got == null:
		return fallback
	if _OptSC.am_front_guard and int(got) != fallback and not _pair_near(st, cpos, foe, int(got)):
		front_rejects += 1
		return fallback
	front_assigns += 1
	return int(got)
	# ЛИПКОЙ ПАРЫ ЗДЕСЬ НЕТ, И ЭТО ЗАМЕРЕНО (живая партия 10.11.2026): прежняя
	# пара, удерживаемая, пока она рядом (_pair_near), оставляла отряд на
	# почти выбитом чужом вместо перехода к соседу — qa_am_front_guard A4
	# «линия жива 14 из 36» против 7 без неё. Смена пары — это и есть
	# переток армии по чужому фронту; цена переназначения снята ниже, в
	# squad_attack_squad (кто в досягаемости — не трогается)

## ── ПАРА ФРОНТА НЕ УВОДИТ В СТОРОНУ (ТЗ 30.10.2026, скриншот 01:29) ──────
## front_pairs раскладывает по оси фронта ВСЕ чужие отряды в радиусе «габарит
## группы + досягаемость + 6 м» (у армии из 10-15 отрядов это 60-75 м) и
## раздаёт их нашим по порядку слева направо: крайний отряд получал крайнего
## врага — волну, идущую мимо в 50-70 м сбоку, — хотя свой враг стоял в
## досягаемости и в секторе марша. Подмена не проверялась ничем, а
## несфорсированная атака на отряд-пару (или подход к угрозе с поводком
## AM_ASSIST_LEASH 100 м) срывала отряд с линии. Пара годится, если её центр
## рядом с найденным врагом, либо не дальше него и в секторе марша
const FRONT_PAIR_NEAR := 12.0
const FRONT_PAIR_SLACK := 6.0
var front_rejects: int = 0

func _pair_near(st: Dictionary, cpos: Vector3, foe: Node3D, fsid: int) -> bool:
	var pc: Vector2 = GameManager.squad_centre_xz(fsid)
	if pc == Vector2.INF or foe == null:
		return false
	var fp: Vector3 = foe.global_position
	if Vector2(pc.x - fp.x, pc.y - fp.z).length() <= FRONT_PAIR_NEAR:
		return true
	var df: float = Vector2(fp.x - cpos.x, fp.z - cpos.z).length()
	var dp: float = Vector2(pc.x - cpos.x, pc.y - cpos.z).length()
	if dp > df + FRONT_PAIR_SLACK:
		return false
	# Сектор марша — тот же, что у скана (_in_march_cone), по центру пары
	var dest: Vector3 = st["dest"]
	var cx: float = dest.x - cpos.x
	var cz: float = dest.z - cpos.z
	var cl: float = sqrt(cx * cx + cz * cz)
	if cl < AM_ARRIVE * 2.0:
		var md: Variant = st.get("mdir")
		if md == null:
			return true
		cx = (md as Vector2).x
		cz = (md as Vector2).y
		cl = 1.0
	var px: float = pc.x - cpos.x
	var pz: float = pc.y - cpos.z
	var pl: float = sqrt(px * px + pz * pz)
	if pl <= AM_SIDE_CONTACT:
		return true
	return (cx * px + cz * pz) / (cl * pl) >= AM_CONE_COS

## Возобновить марш отряда в точку. Строй переносится ЦЕЛИКОМ — тем же
## приёмом, что и приказ игрока (см. GameManager.squad_set_formation через
## SelectionManager). Здесь его нет под рукой, поэтому шлём command_move
## каждому со смещением от центра: взаимное расположение не меняется
func _resume_march(sid: int, alive: Array, dest: Vector3, run: bool) -> void:
	var centroid: Vector3 = GameManager._centroid_of(alive)
	centroid.y = 0.0
	var shift: Vector3 = dest - centroid
	# ── ТОЧКА ПОЗАДИ — СТРОИМСЯ НА МЕСТЕ (ТЗ 31.10.2026) ────────────────────
	# Бой (или погоня по поводку) унёс отряд за его точку в строю группы:
	# марш к ней — марш НАЗАД. Отряд считается дошедшим и строится там, где
	# стоит (смыкание с перецентровкой), режим ждёт группу как у дошедших
	var e_r: Variant = _am.get(sid)
	# Сторож застоя (_stall_check) меряет прогресс от нового марша
	if e_r != null:
		(e_r as Dictionary).erase("prog_d")
	if _OptSC.am_no_reform and e_r != null:
		var md_r: Variant = (e_r as Dictionary).get("mdir")
		# «Позади» — и «почти здесь»: точка ближе AM_REGROUP_AHEAD по ходу
		# раздала бы передним места за спиной (строй глубже этого запаса)
		var back45: bool = false
		if _OptSC.am_resume_back45 and md_r != null:
			var sl: float = Vector2(shift.x, shift.z).length()
			back45 = sl > 0.1 and sl <= AM_BACK45_MAX_M \
				and shift.x * (md_r as Vector2).x + shift.z * (md_r as Vector2).y < AM_RESUME_BACK_COS * sl
		if md_r != null and (back45 or shift.x * (md_r as Vector2).x + shift.z * (md_r as Vector2).y <= AM_REGROUP_AHEAD):
			(e_r as Dictionary)["arrived"] = true
			(e_r as Dictionary)["fighting"] = false
			GameManager.am_marching.erase(sid)
			passed_dest += 1
			GameManager.squad_close_ranks(sid, true)
			return
	# ── РАЗМЕТКА ЕДЕТ ВМЕСТЕ С МАРШЕМ (ТЗ 25.09.2026, найдено qa_attack_move B3) ─
	# Бойцы шли к точке, а места строя (squads[sid]["slots"]) оставались там,
	# где отряд застал бой. Через три секунды окно боя закрывалось, штатное
	# смыкание рядов раздавало бойцам эти места — и отряд вставал в 37 м от
	# точки навсегда (режим Attack-Move висел, возобновлять его было не с чего:
	# «дрались» уже не числилось). Разметка переносится тем же вектором, что
	# и бойцы: форма строя та же, смыкание ведёт к точке, а не назад
	var sq: Variant = GameManager.squads.get(sid)
	if sq != null:
		var old: Array = (sq as Dictionary).get("slots", [])
		if not old.is_empty():
			var sc := Vector3.ZERO
			for p0 in old:
				sc += p0 as Vector3
			sc /= float(old.size())
			sc.y = 0.0
			var moved: Array = []
			for p1 in old:
				moved.append((p1 as Vector3) + (dest - sc))
			var course: Vector3 = shift
			course.y = 0.0
			var cdir: Vector3 = course.normalized() if course.length() > 0.1 else Vector3.FORWARD
			GameManager.squad_set_formation(sid, moved, cdir, false)
			# ── СТРОЙ СОБИРАЕТСЯ ЗАНОВО, А НЕ ПЕРЕНОСИТСЯ РАССЫПАННЫМ ──────────
			# (ТЗ 10.10.2026, блок 2; замер qa_campaign A5: до 20 отставших на
			# отряд и 50 м хвоста). Прежде каждый боец шёл в «свою точку +
			# общий вектор», то есть рассыпание стычки маршировало через всю
			# карту как есть. Теперь каждый получает СВОЁ место разметки в
			# точке назначения — тем же жадным разбором «ячейка спереди назад
			# → ближайший боец», что у смыкания рядов (SquadFormation): отряд
			# стягивается в строй на ходу
			if moved.size() >= alive.size():
				_march_to_slots(alive, moved, cdir, run)
				GameManager.squad_note_order(sid, GameManager.ORDER_MOVE, dest)
				return
	for u in alive:
		var un := u as Unit
		if un == null or not un.has_method("command_move"):
			continue
		var p: Vector3 = un.global_position + shift
		p.y = 0.0
		_enqueue(un, sid, OQ_MOVE, p, Vector3.ZERO, run)
	GameManager.squad_note_order(sid, GameManager.ORDER_MOVE, dest)

## Раздать живым места разметки: ячейки по порядку (спереди назад), каждой —
## ближайший ещё не занятый боец. O(n·m) на возобновление марша (60×60 —
## микросекунды, раз на стычку), покадрового пути здесь нет
var regrouped: int = 0
## Отрядов, построенных на месте: бой унёс их за свою точку (ТЗ 31.10.2026)
var passed_dest: int = 0
const AM_PASSED_MAX := 16.0
var passed_far: int = 0
## Точка ближе этого по ходу, м, — строимся на месте, а не маршем к ней
const AM_REGROUP_AHEAD := 4.0
## ТЗ 21.11.2026 (am_resume_back45): своя точка не в секторе ±45° по ходу и
## ближе AM_BACK45_MAX_M — марш назад/вбок не ведётся, отряд строится на месте
const AM_RESUME_BACK_COS := 0.7071
const AM_BACK45_MAX_M := 15.0
## ТЗ 21.11.2026 (am_keep_engaged / am_assist_busy)
const AM_BUSY_FRAC := 0.3
var keep_engaged_skips: int = 0
var assist_busy_skips: int = 0

## Боец уже бьёт живого врага на длине оружия + 1 м — не трогать
func _engaged_at_reach(u: Unit) -> bool:
	if u == null or not is_instance_valid(u):
		return false
	var at = u.attack_target
	if at == null or not is_instance_valid(at) or not (at is Unit):
		return false
	var au := at as Unit
	if au.is_dead() or au.faction == u.faction:
		return false
	var d: Vector3 = au.global_position - u.global_position
	var r: float = u.attack_range + 1.0
	return d.x * d.x + d.z * d.z <= r * r

## Доля бойцов отряда, у которых враг на длине оружия + 1 м
func _busy_frac(alive: Array) -> float:
	if alive.is_empty():
		return 0.0
	var n: int = 0
	for u in alive:
		if _engaged_at_reach(u as Unit):
			n += 1
	return float(n) / float(alive.size())
func _march_to_slots(alive: Array, slots: Array, course: Vector3, run: bool) -> void:
	var n: int = alive.size()
	var px := PackedFloat32Array()
	var pz := PackedFloat32Array()
	px.resize(n); pz.resize(n)
	for i in range(n):
		var p0: Vector3 = (alive[i] as Node3D).global_position
		px[i] = p0.x
		pz[i] = p0.z
	# Раздача по рядам (ручка rank_match, см. SquadFormation.rank_pairs):
	# передние — в передние шеренги, без хода назад сквозь своих
	if _OptSC.rank_match:
		var ui: Array = range(n)
		var si_l: Array = range(mini(n, slots.size()))
		var pr: int = maxi(_SqFormSC._per_row(slots, course), 1)
		for pp in _SqFormSC.rank_pairs(px, pz, ui, slots, si_l, course, pr):
			var un0 := alive[int(pp[1])] as Unit
			if un0 == null or not un0.has_method("command_move"):
				continue
			var sl0: Vector3 = slots[int(pp[0])]
			sl0.y = 0.0
			_enqueue(un0, _sid_of(un0), OQ_MOVE, sl0, course, run)
		regrouped += 1
		return
	var taken := PackedByteArray()
	taken.resize(n)
	var left: int = n
	for si in range(slots.size()):
		if left <= 0:
			break
		var sl: Vector3 = slots[si]
		var best := -1
		var best_d := INF
		for i in range(n):
			if taken[i] == 1:
				continue
			var dx: float = px[i] - sl.x
			var dz: float = pz[i] - sl.z
			var d: float = dx * dx + dz * dz
			if d < best_d:
				best_d = d
				best = i
		if best < 0:
			break
		taken[best] = 1
		left -= 1
		var un := alive[best] as Unit
		if un == null or not un.has_method("command_move"):
			continue
		sl.y = 0.0
		_enqueue(un, _sid_of(un), OQ_MOVE, sl, course, run)
	regrouped += 1

## Кто ударил отряд за последние AM_HIT_SEC (squad_mark_hit). Только живой
## чужой БОЕЦ: постройки Attack-Move не штурмует (см. _scan_enemy)
func _hit_foe(sid: int, lead: Unit) -> Node3D:
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null:
		return null
	var d: Dictionary = sq
	if Unit.game_ms() - int(d.get("last_hit_ms", -100000)) > int(AM_HIT_SEC * 1000.0):
		return null
	var raw: Variant = d.get("last_hit_by")
	# Правило 5: освобождённый объект — проверка на СЫРОЙ ссылке
	if typeof(raw) != TYPE_OBJECT or not is_instance_valid(raw):
		return null
	var fu := raw as Unit
	if fu == null or fu.is_dead() or fu.faction == lead.faction or fu.garrisoned:
		return null
	return fu

## Угроза группы в радиусе помощи (свежая, живая)
func _group_threat_foe(grp: int, cpos: Vector3) -> Node3D:
	var rec: Variant = _grp_threat.get(grp)
	if rec == null:
		return null
	var r: Dictionary = rec
	if Unit.game_ms() - int(r["t"]) > int(AM_THREAT_SEC * 1000.0):
		_grp_threat.erase(grp)
		return null
	var raw: Variant = r["foe"]
	if typeof(raw) != TYPE_OBJECT or not is_instance_valid(raw):
		_grp_threat.erase(grp)
		return null
	var fu := raw as Unit
	if fu == null or fu.is_dead():
		_grp_threat.erase(grp)
		return null
	var fp: Vector3 = fu.global_position
	if Vector2(fp.x - cpos.x, fp.z - cpos.z).length() > maxf(AM_ASSIST_R, _group_span(grp) * 2.0 + 20.0):
		return null
	return fu

## Габарит группы клика: наибольшее расстояние центра отряда до середины
## группы (раз в такт группы — кэш на AM_TICK_SEC)
var _grp_span: Dictionary = {}
func _group_span(grp: int) -> float:
	var now: int = Unit.game_ms()
	var rec: Variant = _grp_span.get(grp)
	if rec != null and now - int((rec as Array)[0]) < int(AM_TICK_SEC * 1000.0):
		return float((rec as Array)[1])
	var pts: Array = []
	var mid := Vector3.ZERO
	for k in _am.keys():
		if int((_am[k] as Dictionary).get("grp", -1)) != grp:
			continue
		var c: Vector2 = GameManager.squad_centre_xz(int(k))
		if c != Vector2.INF:
			pts.append(Vector3(c.x, 0.0, c.y))
			mid += Vector3(c.x, 0.0, c.y)
	var span := 0.0
	if not pts.is_empty():
		mid /= float(pts.size())
		for q in pts:
			span = maxf(span, (q as Vector3).distance_to(mid))
	_grp_span[grp] = [now, span]
	return span

## Подвести отряд (строем, переносом) так, чтобы центр встал в stand_off от
## точки угрозы — разворот стрелков к флангу
func _assist_move(sid: int, alive: Array, cpos: Vector3, fpos: Vector3, stand_off: float) -> void:
	var dir: Vector3 = fpos - cpos
	dir.y = 0.0
	var dist: float = dir.length()
	if dist < 0.1:
		return
	var goal: Vector3 = cpos + dir / dist * maxf(dist - stand_off, 0.0)
	var shift: Vector3 = goal - cpos
	# ── ПЕРЕИЗДАНИЕ ТОЛЬКО ПО ДЕЛУ (живая партия 10.11.2026, am_assist_quiet) ──
	# Подход переиздавался всему отряду каждые 2 с: 17 тыс. command_move в
	# минуту на армию из 26 отрядов, у каждого — скан билета прохода, дорога
	# заново и сброс цели дерущемуся (DROP через command_move 29 тыс. за
	# партию). Идущему примерно туда же и бьющему цель в досягаемости приказ
	# не нужен; получает его вставший и тот, чья точка уехала
	var quiet: bool = _OptSC.am_assist_quiet
	for u in alive:
		var un := u as Unit
		if un == null or not un.has_method("command_move"):
			continue
		var p: Vector3 = un.global_position + shift
		p.y = 0.0
		# Лента фронта (27.11.2026): бой стоит линией, чужие — на кромке дальности.
		# Стрелок, у которого враг УЖЕ в дальности, подходом не сдвигается —
		# иначе идёт без цели и молчит (qa_archer_assault B: 9 % молчащих)
		if _OptSC.front_band_hold and un._is_ranged() \
				and un._find_nearest_enemy_in_range(un.attack_range, "assist_keep") != null:
			continue
		if quiet:
			if un.state == Unit.State.ATTACKING:
				var at = un.attack_target
				if at != null and is_instance_valid(at) \
						and un.global_position.distance_to((at as Node3D).global_position) \
							<= un.attack_range + Unit.INTERCEPT_MARGIN:
					continue
			elif un.state == Unit.State.MOVING and un._march_pending:
				var mt: Vector3 = un._march_target
				if Vector2(mt.x - p.x, mt.z - p.z).length() <= AM_ASSIST_REISSUE_M:
					continue
				# Идёт в район той же точки (отряд растянут, место в строю
				# уехало): 11.6 тыс. переизданий за бой — идущим без цели
				if _OptSC.am_assist_area:
					var up0: Vector3 = un.global_position
					var off: float = Vector2(up0.x - cpos.x, up0.z - cpos.z).length()
					if Vector2(mt.x - goal.x, mt.z - goal.z).length() <= off + AM_ASSIST_REISSUE_M + AM_ASSIST_FAR_K * shift.length():
						continue
				if _OptSC.am_move_quiet_dir and _same_heading(un, p):
					continue
		if _OptSC.cmd_other_stacks:
			var at2 = un.attack_target
			var vo: Vector3 = un._march_target - un.global_position
			var vn: Vector3 = p - un.global_position
			vo.y = 0.0; vn.y = 0.0
			var cs: float = vo.normalized().dot(vn.normalized()) if vo.length() > 0.1 and vn.length() > 0.1 else 1.0
			_mv_tag = _as_why + "|" + un.stat_id + "/" + str(un.state) + ("/цель" if at2 != null and is_instance_valid(at2) else "/без") + ("/mp" if un._march_pending else "/nomp") + "/ост" + str(int(vo.length() / 4.0) * 4) + "/нов" + str(int(vn.length() / 4.0) * 4) + "/cos" + str(int(cs * 5.0))
		_enqueue(un, sid, OQ_MOVE, p, dir / dist, false)
	GameManager.squad_note_order(sid, GameManager.ORDER_MOVE, goal)

var _as_why: String = ""

## ── ПАРА ПОДХОДА ДЕРЖИТСЯ (ТЗ 19.11.2026, ручка am_assist_pair_hold) ───────
## Штурм под [A] на сейве владельца (130-240 приказов хода копейщикам в
## секунду): угроза у группы ОДНА (_grp_threat), а группа — вся армия в 133
## отряда; её переписывает любой отряд, увидевший врага, и отряды в 40-80 м
## раз в 2-6 с разворачивались всем составом на нового противника (трасса
## отряда 160: всадники → копейщики → тролль → копейщики… за 40 с, каждый раз
## 60 приказов). Повтор в ту же точку уже гасится (am_assist_area); шёл поток
## СМЕН цели подхода. Пара, взятая для подхода, держится до AM_PAIR_HOLD_MS:
## смена раньше — только если прежний отряд выбит (меньше AM_PAIR_MIN_ALIVE),
## уходит (дальше, чем был при взятии, на AM_PAIR_FLEE_M) или новый вдвое
## ближе. Раскладку В БОЮ (ветка скана) это не трогает: там переток по чужому
## фронту замерен и нужен (qa_am_front_guard A4)
const AM_PAIR_HOLD_MS := 12000
const AM_PAIR_MIN_ALIVE := 3
const AM_PAIR_CLOSER_K := 0.5
const AM_PAIR_FLEE_M := 15.0
var pair_holds: int = 0

func _assist_pair(st: Dictionary, cpos: Vector3, fresh: int) -> int:
	var now: int = Unit.game_ms()
	var held: int = int(st.get("ap_sid", 0))
	if held > 0 and held != fresh and now - int(st.get("ap_t", 0)) < AM_PAIR_HOLD_MS:
		var q: Variant = GameManager.squads.get(held)
		if q != null:
			var n := 0
			for m in ((q as Dictionary)["members"] as Array):
				if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
					n += 1
					if n >= AM_PAIR_MIN_ALIVE:
						break
			if n >= AM_PAIR_MIN_ALIVE:
				var hc: Vector2 = GameManager.squad_centre_xz(held)
				if hc != Vector2.INF:
					var hd: float = Vector2(hc.x - cpos.x, hc.y - cpos.z).length()
					if hd <= minf(AM_ASSIST_R, float(st.get("ap_d", AM_ASSIST_R)) + AM_PAIR_FLEE_M):
						var keep := true
						if fresh > 0:
							var fc: Vector2 = GameManager.squad_centre_xz(fresh)
							if fc != Vector2.INF and Vector2(fc.x - cpos.x, fc.y - cpos.z).length() < hd * AM_PAIR_CLOSER_K:
								keep = false
						if keep:
							pair_holds += 1
							return held
	if fresh != held:
		st["ap_sid"] = fresh
		st["ap_t"] = now
		st["ap_d"] = AM_ASSIST_R
		if fresh > 0:
			var nc: Vector2 = GameManager.squad_centre_xz(fresh)
			if nc != Vector2.INF:
				st["ap_d"] = Vector2(nc.x - cpos.x, nc.y - cpos.z).length()
	return fresh

## ── ИДУЩЕМУ ТЕМ ЖЕ КУРСОМ ПРИКАЗ НЕ ПЕРЕИЗДАЁТСЯ (ручка am_move_quiet_dir) ──
## Точка подхода едет вместе с врагом, а курс идущего от этого не меняется:
## пока до прежней точки дальше AM_QUIET_LEFT_M и новая лежит в том же
## направлении, новый command_move (дорога, скан билета, сброс цели) не нужен —
## бойца поправит переиздание у самой точки
const AM_QUIET_LEFT_M := 6.0
const AM_QUIET_COS := 0.9

func _same_heading(un: Unit, p: Vector3) -> bool:
	var up: Vector3 = un.global_position
	var mt: Vector3 = un._march_target
	var ox: float = mt.x - up.x
	var oz: float = mt.z - up.z
	var nx: float = p.x - up.x
	var nz: float = p.z - up.z
	var ol: float = sqrt(ox * ox + oz * oz)
	var nl: float = sqrt(nx * nx + nz * nz)
	if ol < AM_QUIET_LEFT_M or nl < AM_QUIET_LEFT_M:
		return false
	return ox * nx + oz * nz >= AM_QUIET_COS * ol * nl
## Идущему к точке ближе этого от новой переиздание подхода не нужно, м
const AM_ASSIST_REISSUE_M := 4.0
## Угроза далеко и идёт навстречу: точка подхода уезжает на метры за такт, а
## курс идущего от этого не меняется — допуск растёт с дистанцией подхода
const AM_ASSIST_FAR_K := 0.3

## ── ЛИНИЯ СТРЕЛЬБЫ ОТРЯДА (ТЗ 13.11.2026, ночь, ручка archer_fire_line) ──
## Прежде (_archers_close_in) каждый не достающий стрелок шёл к БЛИЖАЙШЕМУ к
## нему врагу на 0.8 дальности — по прямой и сам по себе. Все точки ложились
## на дугу вокруг чужого фронта, а перед дугой стояла своя пехота: стрелки
## упирались ей в спины, вставали «забором» по одному, толкались и глохли
## (скриншоты 13.11). Теперь отряд встаёт СВОИМ строем: кирпич cols×rows
## лицом к врагу, передняя шеренга — позади тыла своего ближнего фронта
## (коробки/строя, стоящего между нами и врагом), но не дальше 0.9 дальности
## от ближайшей чужой модели. Место проверяется на занятость своими
## (free_squad_spot) — две роты лучников не встают друг на друга.
## Строится одним приказом всем и держится FIRE_LINE_HOLD_MS (пауза
## «встали — сомкнулись — стреляют»), стреляющий в упор к своей ячейке не
## трогается. Разметка отряда переезжает на линию: после боя строй
## собирается здесь, а не там, где его застал марш
const FIRE_LINE_HOLD_MS := 4000
const FIRE_LINE_OUT_FRAC := 0.25   # доля не достающих, с которой строимся
const FIRE_LINE_FRONT_MIN := 0.72  # передняя шеренга не ближе 0.72 дальности
const FIRE_LINE_FRONT_MAX := 0.9   # и не дальше 0.9 дальности от врага
const FIRE_LINE_LAST_MAX := 0.95   # последняя шеренга не дальше 0.95 дальности
const FIRE_LINE_FRIEND_PAD := 1.6  # зазор до тыла своего фронта, м
const FIRE_LINE_KEEP_M := 1.2      # средний уход от ячеек меньше — строй цел
const FIRE_LINE_SAME_M := 1.0      # идущему в ячейку ближе этого от новой приказ не повторяется
var archer_lines: int = 0          # стендам: сколько раз отряд строил линию
var line_stays: int = 0            # стендам: достающих врага, оставленных стрелять вместо хода на ячейку
var _line_stay: Dictionary = {}    # instance_id → враг в дальности (на один вызов _archers_fire_line)
var _line_res: Dictionary = {}     # sid → [центр линии, полуширина, полуглубина, мс, фракция] (fire_line_reserve)
const FIRE_LINE_GAP_M := 1.2       # зазор между линиями соседних отрядов, м

func _archers_fire_line(sid: int, st: Dictionary, alive: Array, fsid: int, foe: Node3D,
		force: bool = false) -> bool:
	var now_l: int = Unit.game_ms()
	if not force and now_l - int(st.get("line_t", -100000)) < FIRE_LINE_HOLD_MS:
		return true                  # строимся — поштучных подходов нет
	var sq_raw: Variant = GameManager.squads.get(sid)
	if sq_raw == null:
		return false
	var sq: Dictionary = sq_raw
	# Точки врага: живой состав отряда-цели, иначе сам враг
	var fx := PackedFloat32Array()
	var fz := PackedFloat32Array()
	if fsid > 0:
		var fsq: Variant = GameManager.squads.get(fsid)
		if fsq != null:
			for f0 in ((fsq as Dictionary)["members"] as Array):
				if f0 != null and is_instance_valid(f0) and not (f0 as Unit).is_dead():
					var fp0: Vector3 = (f0 as Node3D).global_position
					fx.append(fp0.x)
					fz.append(fp0.z)
	if fx.is_empty():
		var fp: Vector3 = foe.global_position
		fx.append(fp.x)
		fz.append(fp.z)
	var men: Array = []
	var cx := 0.0
	var cz := 0.0
	var rng := INF
	var out := 0
	_line_stay.clear()
	for u in alive:
		var un := u as Unit
		if un.retreating or un._panicked:
			continue
		men.append(un)
		var mp: Vector3 = un.global_position
		cx += mp.x
		cz += mp.z
		rng = minf(rng, un.attack_range)
		var bd2 := INF
		for k in range(fx.size()):
			bd2 = minf(bd2, (fx[k] - mp.x) * (fx[k] - mp.x) + (fz[k] - mp.z) * (fz[k] - mp.z))
		if bd2 > un.attack_range * un.attack_range * 0.9025:
			# ── ДОСТАЁТ ДРУГОГО — НЕ «НЕ ДОСТАЁТ» (ТЗ 22.11.2026, ручка
			# fire_line_in_range_stay) ──────────────────────────────────
			# «Не достаёт» мерилось только до отряда-цели fsid: стрелок с
			# другим врагом в дальности (соседний отряд, постройка) считался
			# вне линии и уводился на ячейку — 4 с хода без выстрела, и так
			# каждое перестроение (зонд qa_am_archers_mass/Save: 42 эпизода
			# «MOVING, нет цели» и 57 «IDLE, нет цели» от _archers_fire_line)
			if _OptSC.fire_line_in_range_stay:
				var alt: Node3D = un._find_nearest_enemy_in_range(un.attack_range, "fire_line")
				if alt != null:
					_line_stay[un.get_instance_id()] = alt
					continue
			out += 1
	var n: int = men.size()
	if n < 3 or rng == INF or (not force and float(out) < float(n) * FIRE_LINE_OUT_FRAC):
		return false
	cx /= float(n)
	cz /= float(n)
	# Ближайшая к центру отряда чужая модель — «передний край» врага
	var bi := 0
	var bdc := INF
	for k in range(fx.size()):
		var dd: float = (fx[k] - cx) * (fx[k] - cx) + (fz[k] - cz) * (fz[k] - cz)
		if dd < bdc:
			bdc = dd
			bi = k
	var F := Vector3(fx[bi], 0.0, fz[bi])
	var dir := Vector3(cx - F.x, 0.0, cz - F.z)
	if dir.length_squared() < 0.01:
		return false
	dir = dir.normalized()                     # от врага к нам
	var across := Vector3(-dir.z, 0.0, dir.x)
	# Кирпич: до 12 в шеренге, 1-4 шеренги
	var rows: int = clampi(int(ceil(float(n) / 12.0)), 1, 4)
	var cols: int = int(ceil(float(n) / float(rows)))
	var step: float = GameManager._block_slot_step(men)
	var depth: float = maxf(GameManager.BLOCK_ROW_DEPTH, step) * 1.25
	var half_w: float = float(cols - 1) * 0.5 * step
	# Тыл своего ближнего фронта между нами и врагом
	var fac: int = (men[0] as Unit).faction
	var rear := 0.0
	for k2 in GameManager.squads.keys():
		var s2: int = int(k2)
		if s2 == sid:
			continue
		var q2: Dictionary = GameManager.squads[s2]
		if int(q2.get("faction", -1)) != fac:
			continue
		var m2: Array = q2["members"]
		if m2.is_empty() or not is_instance_valid(m2[0]) or _ranged(m2[0] as Unit):
			continue                           # стрелки и пустые — не фронт
		var c2: Vector2 = GameManager.squad_centre_xz(s2)
		if c2 == Vector2.INF:
			continue
		var t2: float = (c2.x - F.x) * dir.x + (c2.y - F.z) * dir.z
		if t2 < -2.0 or t2 > rng:
			continue
		var l2: float = (c2.x - F.x) * across.x + (c2.y - F.z) * across.z
		if absf(l2) > half_w + 6.0:
			continue
		rear = maxf(rear, t2 + 3.0)
	var d_front: float = clampf(maxf(rng * FIRE_LINE_FRONT_MIN, rear + FIRE_LINE_FRIEND_PAD),
		rng * FIRE_LINE_FRONT_MIN, rng * FIRE_LINE_FRONT_MAX)
	# ── ЗАДНЯЯ ШЕРЕНГА ТОЖЕ ДОСТАЁТ (жалоба 20.11.2026, ручка fire_line_rows_reach) ─
	# Свой фронт между нами и врагом отодвигает переднюю шеренгу к 0.9 дальности,
	# а вторая-третья (шаг depth) ложились ЗА дальность лука: «задние лучники
	# упираются во впереди стоящих, не могут подойти и не стреляют» — до трети
	# отряда в покое в 0.5-1 м за дальностью. Шеренг — сколько помещается до
	# FIRE_LINE_LAST_MAX дальности (строй шире, но не уже двух шеренг), передняя
	# подаётся вперёд ровно настолько, чтобы последняя доставала
	if _OptSC.fire_line_rows_reach:
		var last_max: float = rng * FIRE_LINE_LAST_MAX
		var fit: int = int(floor((last_max - d_front) / depth)) + 1
		if fit < rows:
			rows = maxi(fit, mini(rows, 2))
			cols = int(ceil(float(n) / float(rows)))
			d_front = clampf(d_front, rng * FIRE_LINE_FRONT_MIN,
				maxf(last_max - depth * float(rows - 1), rng * FIRE_LINE_FRONT_MIN))
	var mid: Vector3 = F + dir * (d_front + depth * float(rows - 1) * 0.5)
	var spot: Vector3 = GameManager.free_squad_spot(sid, mid)
	# Свободное место — не ближе к врагу, чем позволяет передняя шеренга
	var toward: float = (spot - mid).dot(dir)
	if toward < 0.0 and d_front + toward < rng * FIRE_LINE_FRONT_MIN:
		spot -= dir * toward
	# ── ЛИНИИ СОСЕДНИХ ОТРЯДОВ НЕ ЛОЖАТСЯ ДРУГ НА ДРУГА (ТЗ 22.11.2026, ручка
	# fire_line_reserve) ───────────────────────────────────────────────────
	# free_squad_spot смотрит на посты соседей, а приказ линии уходит в
	# очередь (_enqueue) и посты переписывает только при раздаче: два отряда
	# в колонне (один за другим) в одном такте видели одного и того же
	# «ближайшего врага» и строили линию в ОДНОЙ точке — «задние лучники в
	# кашу» (qa_am_archers_mass A5: центры трёх пар ближе 3 м). Свежая линия
	# соседа — бронь: новая сдвигается от неё ВДОЛЬ фронта, не отходя от врага
	var half_mine: float = float(cols - 1) * 0.5 * step + step * 0.5
	var deep_mine: float = depth * float(rows) * 0.5 + 0.3
	# Бронь соседа сдвинула линию — отряд обязан отойти вбок: достающих не
	# оставляем на месте (иначе линия «строится», а тела стоят в соседе)
	var res_moved := false
	if _OptSC.fire_line_reserve:
		# Брони — свежие линии соседей и (archer_declump) стоящие отряды
		# стрелков своей стороны по ЖИВОМУ центру: их посты лежат у точки [A],
		# а тела — здесь, и free_squad_spot их не видел
		if _OptSC.archer_declump or _OptSC.archer_line_behind:
			_live_archer_res(sid, fac, spot, now_l)
		# ── ПОЗАДИ СОСЕДА ИЛИ В ПЕРВОЕ СВОБОДНОЕ МЕСТО (ТЗ 22.11.2026, вечер,
		# ручка archer_line_behind) ── прежний сдвиг ВДОЛЬ фронта на ширину
		# брони упирался в следующего соседа (8 отрядов лучников в две линии:
		# 4 передних стоят почти вплотную) и за три прохода сдавался — линия
		# ложилась в соседа (qa_am_archers_mass A5, центры пар в 2.5 м).
		# Теперь кандидаты по порядку: на месте → позади ближнего к врагу
		# соседа, если последняя шеренга ещё достаёт (0.95 дальности) → вбок
		# по обе стороны до LINE_SIDE_TRIES ширин; берётся первое место, не
		# задевающее НИ ОДНОЙ брони. Не нашлось — прежний сдвиг
		if _OptSC.archer_line_behind:
			var picked: Variant = _line_free_spot(sid, fac, spot, F, dir, across,
				half_mine, deep_mine, depth, rows, rng, now_l)
			if picked != null:
				if (picked as Vector3).distance_to(spot) > 0.3:
					res_moved = true
				spot = picked
		for _pass in range(0 if (_OptSC.archer_line_behind and _line_free_ok) else 3):
			var moved := false
			for k3 in _line_res.keys():
				var s3: int = int(k3)
				if s3 < 0:
					s3 = -s3 - 1               # бронь по живому центру отряда
				if s3 == sid:
					continue
				var rv: Array = _line_res[k3]
				if now_l - int(rv[3]) > FIRE_LINE_HOLD_MS * 2 or int(rv[4]) != fac \
						or not GameManager.squads.has(s3):
					_line_res.erase(k3)
					continue
				var oc: Vector3 = rv[0]
				var dv := Vector3(spot.x - oc.x, 0.0, spot.z - oc.z)
				var lat: float = dv.dot(across)
				var lon: float = dv.dot(dir)
				var need_w: float = half_mine + float(rv[1]) + FIRE_LINE_GAP_M
				var need_d: float = deep_mine + float(rv[2])
				if absf(lat) >= need_w or absf(lon) >= need_d:
					continue
				var sgn: float = signf(lat)
				if absf(lat) < 0.05:
					sgn = 1.0 if (sid % 2) == 0 else -1.0
				spot += across * (sgn * need_w - lat)
				moved = true
				res_moved = true
			if not moved:
				break
		_line_res[sid] = [spot, half_mine, deep_mine, now_l, fac]
	var shift: Vector3 = Vector3(spot.x - mid.x, 0.0, spot.z - mid.z)
	var slots: Array = []
	var tail_from: int = (n / cols) * cols
	for i in range(n):
		var col: int = i % cols
		var row: int = i / cols
		var row_n: int = cols if i < tail_from else n - tail_from
		var off_x: float = (float(col) - float(row_n - 1) * 0.5) * step
		var p: Vector3 = F + shift + dir * (d_front + float(row) * depth) + across * off_x
		if not GameManager.is_passable(p.x, p.z):
			var np: Vector2 = GameManager.nearest_passable(p.x, p.z)
			if np.is_finite():
				p = Vector3(np.x, 0.0, np.y)
		p.y = GameManager.get_terrain_height(p.x, p.z)
		slots.append(p)
	# Раздача: передняя шеренга первой, каждой ячейке — ближайший свободный
	var taken := PackedByteArray()
	taken.resize(n)
	var pick: Array = []
	pick.resize(n)
	var drift := 0.0
	for i in range(n):
		var sp: Vector3 = slots[i]
		var bj := -1
		var bdj := INF
		for j in range(n):
			if taken[j] != 0:
				continue
			var mj: Vector3 = (men[j] as Node3D).global_position
			var dj: float = (mj.x - sp.x) * (mj.x - sp.x) + (mj.z - sp.z) * (mj.z - sp.z)
			if dj < bdj:
				bdj = dj
				bj = j
		taken[bj] = 1
		pick[i] = bj
		drift += sqrt(bdj)
	if res_moved:
		force = true
	if not force and drift / float(n) < FIRE_LINE_KEEP_M:
		return false                           # строй уже стоит — стреляют сами
	var face: Vector3 = -dir
	for i in range(n):
		var un2: Unit = men[int(pick[i])]
		var sp2: Vector3 = slots[i]
		var mp2: Vector3 = un2.global_position
		var d_slot: float = Vector2(sp2.x - mp2.x, sp2.z - mp2.z).length()
		if d_slot < 0.6:
			continue
		# Достающий врага с места на ячейку не идёт — бьёт (fire_line_in_range_stay)
		if _OptSC.fire_line_in_range_stay and not force \
				and not (_OptSC.archer_declump and un2.line_walk_until_ms > now_l):
			var stay: Variant = _line_stay.get(un2.get_instance_id())
			var shooting: bool = false
			if un2.state == Unit.State.ATTACKING:
				var at0 = un2.attack_target
				if at0 != null and is_instance_valid(at0):
					var ap0: Vector3 = (at0 as Node3D).global_position
					shooting = Vector2(ap0.x - mp2.x, ap0.z - mp2.z).length() <= un2.fire_range_to(at0)
			if stay == null and not shooting:
				stay = un2._find_nearest_enemy_in_range(un2.attack_range, "fire_line")
			if shooting:
				continue
			if stay != null and is_instance_valid(stay):
				_enqueue(un2, sid, OQ_ATTACK, stay, false, null)
				line_stays += 1
				continue
		# Стреляющий по цели в дальности — только если ячейка далеко
		# (ТЗ 15.11.2026, ручка fire_line_keep_shooters: стреляющего не снимаем
		# с цели вовсе — прежде ячейка дальше 2.5 м уводила его со стрельбы, и
		# до 3/4 отряда замолкали на время перестроения по врагу, идущему на них)
		if not force and un2.state == Unit.State.ATTACKING and (d_slot < 2.5 or _OptSC.fire_line_keep_shooters):
			var at = un2.attack_target
			if at != null and is_instance_valid(at):
				var ap: Vector3 = (at as Node3D).global_position
				if Vector2(ap.x - mp2.x, ap.z - mp2.z).length() <= un2.attack_range:
					continue
		# Уже идёт в эту ячейку (линия сдвинулась меньше чем на шаг) или тем же
		# курсом — приказ не повторяется (ТЗ 19.11.2026, am_move_quiet_dir)
		if _OptSC.am_move_quiet_dir and un2.state == Unit.State.MOVING and un2._march_pending:
			var mt2: Vector3 = un2._march_target
			if Vector2(mt2.x - sp2.x, mt2.z - sp2.z).length() <= FIRE_LINE_SAME_M or _same_heading(un2, sp2):
				continue
		if _OptSC.cmd_other_stacks: _mv_tag = "line|" + un2.stat_id + "/" + str(un2.state)
		# Отход вбок от соседа (бронь/расцепка) перехват «враг в дальности —
		# встал» не гасит, пока боец не дойдёт до ячейки (Unit.line_walk_until_ms)
		if force and (_OptSC.archer_declump or (_OptSC.archer_line_behind and _OptSC.archer_line_declump)):
			un2.line_walk_until_ms = now_l + int(clampf(d_slot / maxf(un2.move_speed, 0.5) * 1000.0 + 800.0, 1000.0, 6000.0))
		_enqueue(un2, sid, OQ_MOVE, sp2, face, false)
	sq["slots"] = slots
	sq["course"] = face
	st["line_t"] = now_l
	st["adv_t"] = now_l
	archer_lines += 1
	return true

const LINE_SIDE_TRIES := 5
var line_behind: int = 0           # стендам: линий, вставших позади соседа
var line_side: int = 0             # стендам: линий, ушедших вбок в свободное место
var _line_free_ok: bool = false

## Первое место линии, не задевающее ни одной брони своей стороны (см. выше).
## null — броней рядом нет вовсе (место как есть)
func _line_free_spot(sid: int, fac: int, spot: Vector3, F: Vector3, dir: Vector3,
		across: Vector3, half_mine: float, deep_mine: float, depth: float, rows: int,
		rng: float, now_l: int) -> Variant:
	_line_free_ok = false
	var res: Array = []
	for k3 in _line_res.keys():
		var s3: int = int(k3)
		if s3 < 0:
			s3 = -s3 - 1
		if s3 == sid:
			continue
		var rv: Array = _line_res[k3]
		if now_l - int(rv[3]) > FIRE_LINE_HOLD_MS * 2 or int(rv[4]) != fac \
				or not GameManager.squads.has(s3):
			continue
		res.append(rv)
	if res.is_empty():
		_line_free_ok = true
		return spot
	var cands: Array = [spot]
	var kinds: Array = [0]
	# Позади каждого задетого соседа, ближнего к врагу
	var mid_d: float = (spot - F).dot(dir)
	var last_max: float = rng * FIRE_LINE_LAST_MAX + 0.01
	for rv in res:
		var oc: Vector3 = rv[0]
		var dv := Vector3(spot.x - oc.x, 0.0, spot.z - oc.z)
		var lat: float = dv.dot(across)
		var lon: float = dv.dot(dir)
		if absf(lat) >= half_mine + float(rv[1]) + FIRE_LINE_GAP_M or absf(lon) >= deep_mine + float(rv[2]):
			continue
		if lon < -0.5:
			continue                         # сосед позади нас — назад не нам
		var back: float = deep_mine + float(rv[2]) + 0.3 - lon
		if mid_d + back + depth * float(rows - 1) * 0.5 <= last_max:
			cands.append(spot + dir * back)
			kinds.append(1)
	var w_step: float = half_mine * 2.0 + FIRE_LINE_GAP_M
	for j in range(1, LINE_SIDE_TRIES + 1):
		for sg in [1.0, -1.0]:
			cands.append(spot + across * (sg * w_step * float(j) * 0.5))
			kinds.append(2)
	for ci in range(cands.size()):
		var c: Vector3 = cands[ci]
		if not GameManager.is_passable(c.x, c.z):
			continue
		var hit := false
		for rv2 in res:
			var oc2: Vector3 = rv2[0]
			var dv2 := Vector3(c.x - oc2.x, 0.0, c.z - oc2.z)
			if absf(dv2.dot(across)) < half_mine + float(rv2[1]) + FIRE_LINE_GAP_M \
					and absf(dv2.dot(dir)) < deep_mine + float(rv2[2]):
				hit = true
				break
		if hit:
			continue
		_line_free_ok = true
		if int(kinds[ci]) == 1:
			line_behind += 1
		elif int(kinds[ci]) == 2:
			line_side += 1
		return c
	return null

## ── ОТРЯДЫ СТРЕЛКОВ НЕ СЛИПАЮТСЯ (ТЗ 22.11.2026, ручка archer_declump) ──────
## Отряды лучников в колонне (один за другим) под [A]: передний встаёт там,
## где враг вошёл в дальность (перехват марша, Unit — am_archer_hold_fire),
## задний идёт тем же курсом до той же дистанции — то есть ВХОДИТ в передний
## и встаёт в нём («задние в кашу», qa_am_archers_mass A5: центры пар
## ближе 3 м). Линию стрельбы он не строит — достаёт. Здесь: центр отряда
## ближе DECLUMP_K × (сумма габаритов) к стоящему отряду стрелков своей
## стороны, и мы дальше от врага (пришли позже) — линия «с силой» (без
## порогов «не достающих» и «строй цел»), бронь соседа уводит её вдоль
## фронта. Не чаще DECLUMP_CD_MS на отряд
const DECLUMP_K := 0.75
const DECLUMP_CD_MS := 9000
var declumps: int = 0

func _archers_declump(sid: int, st: Dictionary, alive: Array, fsid: int, foe: Node3D) -> bool:
	var now_d: int = Unit.game_ms()
	if now_d - int(st.get("declump_t", -100000)) < DECLUMP_CD_MS:
		return false
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	if c == Vector2.INF or foe == null or not is_instance_valid(foe):
		return false
	var r_me: float = GameManager.squad_spot_radius(sid)
	if r_me <= 0.0:
		return false
	var fp: Vector3 = foe.global_position
	var my_d: float = Vector2(fp.x - c.x, fp.z - c.y).length()
	var fac: int = (alive[0] as Unit).faction
	var hit := false
	for k in GameManager._archer_squads():
		var s2: int = int(k)
		if s2 == sid:
			continue
		var q2: Variant = GameManager.squads.get(s2)
		if q2 == null or int((q2 as Dictionary).get("faction", -1)) != fac:
			continue
		var c2: Vector2 = GameManager.squad_centre_xz(s2)
		if c2 == Vector2.INF:
			continue
		var r2: float = GameManager.squad_spot_radius(s2)
		if c.distance_to(c2) >= (r_me + r2) * DECLUMP_K:
			continue
		# Уходит тот, кто дальше от врага (пришёл позже); равные — по номеру
		var d2: float = Vector2(fp.x - c2.x, fp.z - c2.y).length()
		if d2 > my_d + 0.5 or (absf(d2 - my_d) <= 0.5 and s2 > sid):
			continue
		hit = true
		break
	if not hit:
		return false
	st["declump_t"] = now_d
	if _archers_fire_line(sid, st, alive, fsid, foe, true):
		declumps += 1
		return true
	return false

## Брони по живым центрам стоящих отрядов стрелков своей стороны в 40 м от
## точки линии (archer_declump): [центр, габарит, габарит, мс, фракция]
func _live_archer_res(sid: int, fac: int, at: Vector3, now_l: int) -> void:
	for k in GameManager._archer_squads():
		var s2: int = int(k)
		if s2 == sid:
			continue
		var q2: Variant = GameManager.squads.get(s2)
		if q2 == null or int((q2 as Dictionary).get("faction", -1)) != fac:
			continue
		# Линия соседа — куда он идёт, живой центр — где он стоит: тела
		# стрелков, вставших по перехвату [A], до ячеек линии не доходят
		var c2: Vector2 = GameManager.squad_centre_xz(s2)
		if c2 == Vector2.INF or Vector2(at.x - c2.x, at.z - c2.y).length() > 40.0:
			continue
		var r2: float = GameManager.squad_spot_radius(s2)
		if r2 <= 0.0:
			continue
		# Срок брони — «сейчас минус почти весь срок»: на следующий вызов её
		# пересчитают по живому центру заново
		_line_res[-s2 - 1] = [Vector3(c2.x, 0.0, c2.y), r2, r2, now_l - FIRE_LINE_HOLD_MS * 2 + 1, fac]

## Стрелки отряда, не достающие до цели, идут к ней на 0.8 своей дальности
## (ручка am_archer_standoff). Точка цели — центр чужого отряда-цели (fsid) или
## сам враг. Не чаще раза в 2 с на отряд: приказ будит бойца и метит позу
func _archers_close_in(sid: int, st: Dictionary, alive: Array, fsid: int, foe: Node3D) -> void:
	if _OptSC.archer_fire_line and (_OptSC.archer_declump or (_OptSC.archer_line_behind and _OptSC.archer_line_declump)) \
			and _archers_declump(sid, st, alive, fsid, foe):
		return
	if _OptSC.archer_fire_line and _archers_fire_line(sid, st, alive, fsid, foe):
		return
	var now_a: int = Unit.game_ms()
	if now_a - int(st.get("adv_t", -100000)) < 2000:
		return
	var fpos: Vector3 = foe.global_position
	fpos.y = 0.0
	# Живой состав чужого отряда — один раз: каждому стрелку подход меряется
	# до БЛИЖАЙШЕЙ к нему модели, а не до центра чужого отряда (ТЗ 03.11.2026,
	# п. 2: передние тролли оказывались заметно ближе центра — стрелок
	# «подходил на 0.8 дальности» вплотную к ним)
	var fmem: Array = []
	if fsid > 0 and _OptSC.am_archer_hold_fire:
		var fsq: Variant = GameManager.squads.get(fsid)
		if fsq != null:
			for f0 in ((fsq as Dictionary)["members"] as Array):
				if f0 != null and is_instance_valid(f0) and not (f0 as Unit).is_dead():
					fmem.append(f0)
	elif fsid > 0:
		var fc: Vector2 = GameManager.squad_centre_xz(fsid)
		if fc != Vector2.INF:
			fpos = Vector3(fc.x, 0.0, fc.y)
	var sent := 0
	for u in alive:
		var un := u as Unit
		if un.retreating or un._panicked:
			continue
		var mp: Vector3 = un.global_position
		mp.y = 0.0
		# ── «АТАКУЕТ» ЦЕЛЬ ЗА ДАЛЬНОСТЬЮ — ТОЖЕ ПОДХОДИТ (ТЗ 04.11.2026) ──────
		# Стенд qa_am_army: 210 лучников в ATTACKING держали цели в 16-21 м
		# при дальности 15 и не стреляли (100 стрел за 10 с вместо ~700):
		# стрелок не преследует, а этот проход ATTACKING пропускал целиком.
		# Пропускаем только того, кто цель ДОСТАЁТ
		if un.state == Unit.State.ATTACKING:
			if not _OptSC.am_archer_reach_fix:
				continue
			var at = un.attack_target
			if at == null or not is_instance_valid(at):
				continue
			var ap: Vector3 = (at as Node3D).global_position
			if Vector2(ap.x - mp.x, ap.z - mp.z).length() <= un.attack_range:
				continue
		if not fmem.is_empty():
			var bd := INF
			for f1 in fmem:
				var fp1: Vector3 = (f1 as Node3D).global_position
				var dd: float = Vector2(fp1.x - mp.x, fp1.z - mp.z).length()
				if dd < bd:
					bd = dd
					fpos = Vector3(fp1.x, 0.0, fp1.z)
		var d: float = mp.distance_to(fpos)
		var rng: float = un.attack_range
		if d <= rng * 0.95 or d < 0.1:
			continue
		var dir: Vector3 = (fpos - mp) / d
		var goal: Vector3 = mp + dir * (d - rng * 0.8)
		_enqueue(un, sid, OQ_MOVE, goal, dir, false)
		sent += 1
	if sent > 0:
		st["adv_t"] = now_a
		archer_standoffs += 1

## Радиус ВСТУПЛЕНИЯ В БОЙ по роду войск вожака. Пол — собственный радиус
## инициативы бойца (AGGRO_RADIUS): ниже него отряд перестал бы замечать тех,
## на кого и без всякого Attack-Move бросился бы сам
## Есть ли у кого-то из отряда живая цель — отряд ещё в бою, «зачищено»
## объявлять рано. O(n) раз в такт на отряд (0.3 с), покадрового пути нет
func _any_engaged(alive: Array) -> bool:
	for u in alive:
		var un := u as Unit
		if un == null or un.state != Unit.State.ATTACKING:
			continue
		var t = un.attack_target
		if t != null and is_instance_valid(t) and not t.is_dead():
			# Добивание бегущего в панике отряд в бою не держит (am_no_panic_chase):
			# стрелок, стреляющий по разбежавшимся, иначе стоял весь бой
			if _OptSC.am_no_panic_chase and t is Unit and (t as Unit).is_panicked():
				continue
			return true
	return false

## Бегущий в панике — не повод сворачивать с марша [A] (ручка am_no_panic_chase):
## никому — если он позади по курсу приказа; стрелкам — и если он за дальностью
## лука от центра (подходить к бегущему незачем, в дальности бьют с места)
var panic_skips: int = 0
func _flee_skip(st: Dictionary, lead: Unit, cpos: Vector3, foe: Node3D) -> bool:
	if not _OptSC.am_no_panic_chase or foe == null or not (foe is Unit):
		return false
	var fu := foe as Unit
	if not fu.is_panicked() and not GameManager.squad_panicked(fu.squad_id):
		return false
	var fp: Vector3 = fu.global_position
	if _ranged(lead) and Vector2(fp.x - cpos.x, fp.z - cpos.z).length() > lead.attack_range:
		panic_skips += 1
		return true
	var cv: Variant = st.get("course0")
	if cv == null:
		cv = st.get("mdir")
	if cv == null:
		return false
	# Рукопашный отряд, сам сцепившийся с этим отрядом (csid), добивает его
	# бегущих рядом (am_squad_engage, ENGAGE_KEEP_R); чужих бегущих позади — нет
	if not _ranged(lead) and int(st.get("csid", 0)) == fu.squad_id \
			and Vector2(fp.x - cpos.x, fp.z - cpos.z).length() <= ENGAGE_KEEP_R:
		return false
	if (fp.x - cpos.x) * (cv as Vector2).x + (fp.z - cpos.z) * (cv as Vector2).y < 0.0:
		panic_skips += 1
		return true
	return false

## Цель бойца, который РЕАЛЬНО рубится: ATTACKING, цель — живой чужой боец в
## досягаемости его оружия (+ CONTACT_SLACK_M). Устаревшая цель за спиной и
## погоня в счёт не идут. Паникующий/отходящий — не бой (ручка am_squad_engage)
const CONTACT_SLACK_M := 1.5
## Ввязавшийся отряд держит чужой отряд целью, пока тот жив и ближе этого к центру
const ENGAGE_KEEP_R := 20.0
var engage_joins: int = 0

## Ближайший к точке живой боец отряда fsid не дальше r; null — нет такого
func _squad_foe_near(fsid: int, at: Vector3, r: float) -> Unit:
	if fsid <= 0:
		return null
	var sq: Variant = GameManager.squads.get(fsid)
	if sq == null:
		return null
	var best: Unit = null
	var bd: float = r * r
	for m in ((sq as Dictionary)["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if u == null or u.is_dead() or u.garrisoned:
			continue
		var dx: float = u.global_position.x - at.x
		var dz: float = u.global_position.z - at.z
		var d2: float = dx * dx + dz * dz
		if d2 < bd:
			bd = d2
			best = u
	return best
func _contact_foe(alive: Array) -> Unit:
	for u in alive:
		var un := u as Unit
		if un == null or un.state != Unit.State.ATTACKING or un.retreating or un.is_panicked():
			continue
		var t = un.attack_target
		# Правило 5: проверка на СЫРОЙ ссылке до приведения
		if t == null or not is_instance_valid(t) or not (t is Unit):
			continue
		var tu := t as Unit
		if tu.is_dead() or tu.faction == un.faction or tu.garrisoned:
			continue
		var r: float = un.attack_range + CONTACT_SLACK_M
		var dx: float = tu.global_position.x - un.global_position.x
		var dz: float = tu.global_position.z - un.global_position.z
		if dx * dx + dz * dz <= r * r:
			return tu
	return null

## ── ПОДДЕРЖКА СТРЕЛКАМИ (ручка am_archer_support) ─────────────────────────
## Противник ближайшего СВОЕГО дерущегося отряда не дальше (дальность лука +
## AM_SUPPORT_R) от центра отряда стрелков. Перебор отрядов — раз в
## AM_SUPPORT_MS на отряд, между переборами держится прежний ответ (пока жив
## и в радиусе). Глухой лес на прямой — не видим (правило forest_scan_los).
## Идущий к далёкой точке — только в секторе марша; у своей точки (или уже
## дошедший) помогает в любую сторону: «сектор последнего хода» у приказа в
## точку под ногами — случайный шаг на место в сетке группы
const AM_SUPPORT_R := 28.0
const AM_SUPPORT_MS := 1000
## Дошедшие под [A] стрелки помогают своим не дальше дальности + столько (Б3)
const AM_SUPPORT_R_DEST := 10.0
var support_joins: int = 0

func _support_foe(sid: int, st: Dictionary, lead: Unit, cpos: Vector3) -> Unit:
	var r: float = lead.attack_range + AM_SUPPORT_R
	var now_u: int = Unit.game_ms()
	# Уже вышедший на поддержку сектором не проверяется: точка [A] осталась за
	# спиной, и «сектор хода к ней» вернул бы отряд назад с полдороги (качели
	# подход ↔ возврат: 10 м за 20 с и ни одного выстрела)
	var on: bool = bool(st.get("sup_on", false))
	var was_at: bool = bool(st.get("arrived", false)) \
			or cpos.distance_to(st["dest"] as Vector3) < AM_ARRIVE * 2.0
	# Решение владельца 21.11.2026 (am_archer_hold_at_dest): дошли — стоим и
	# бьём тех, кто в дальности; подход к бою своих — только на марше
	if _OptSC.am_archer_hold_at_dest and was_at:
		# ТЗ 22.11.2026, п. Б3 (am_archer_dest_scan): дошедшие стрелки не
		# стоят, когда свои дерутся в нескольких метрах за дальностью лука —
		# подходят на короткий шаг (дальность + AM_SUPPORT_R_DEST), а не на 28 м
		if not _OptSC.am_archer_dest_scan:
			st.erase("sup_foe")
			st.erase("sup_on")
			return null
		r = lead.attack_range + AM_SUPPORT_R_DEST
	var at_dest: bool = on or bool(st.get("arrived", false)) \
		or cpos.distance_to(st["dest"] as Vector3) < AM_ARRIVE * 2.0
	if now_u < int(st.get("sup_next", 0)):
		var raw: Variant = st.get("sup_foe")
		if typeof(raw) == TYPE_OBJECT and is_instance_valid(raw) and not (raw as Unit).is_dead():
			var rp: Vector3 = (raw as Unit).global_position
			if Vector2(rp.x - cpos.x, rp.z - cpos.z).length() <= r + 4.0 \
					and (at_dest or _in_march_cone(st, cpos, raw as Unit)):
				return raw as Unit
			st.erase("sup_foe")       # прежний ушёл/пал — перебор вне очереди
		else:
			st.erase("sup_foe")
			return null
	st["sup_next"] = now_u + AM_SUPPORT_MS
	var fac: int = lead.faction
	var best: Unit = null
	var bd: float = r + (4.0 if on else 0.0)
	for k in GameManager.squads:
		var s2: int = int(k)
		if s2 == sid:
			continue
		var q2: Dictionary = GameManager.squads[k]
		if int(q2.get("faction", -1)) != fac or not GameManager.squad_in_combat(s2):
			continue
		var c2: Vector2 = GameManager.squad_centre_xz(s2)
		if c2 == Vector2.INF or Vector2(c2.x - cpos.x, c2.y - cpos.z).length() > r + 12.0:
			continue
		# Ближайший к нам противник этого отряда: цель того, кто реально бьётся
		for m in (q2["members"] as Array):
			if m == null or not is_instance_valid(m):
				continue
			var mu := m as Unit
			if mu == null or mu.is_dead() or mu.state != Unit.State.ATTACKING:
				continue
			var t = mu.attack_target
			if t == null or not is_instance_valid(t) or not (t is Unit) or (t as Unit).is_dead():
				continue
			var tu := t as Unit
			if tu.is_panicked() or tu.retreating:
				continue
			var tp: Vector3 = tu.global_position
			var d: float = Vector2(tp.x - cpos.x, tp.z - cpos.z).length()
			if d < bd:
				bd = d
				best = tu
	if best != null:
		if not at_dest and not _in_march_cone(st, cpos, best):
			best = null
		elif _OptSC.forest_scan_los and GameManager.forest_between(cpos, best.global_position):
			best = null
	if best != null:
		st["sup_foe"] = best
		st["sup_on"] = true
		if was_at and not on and bool(st.get("watch", false)):
			st["sup_stay"] = true
	else:
		st.erase("sup_foe")
		st.erase("sup_on")
	return best

## ── ДОЗОР СТРЕЛКОВ ПОСЛЕ [A] (жалоба 20.11.2026, ручка am_archer_watch) ────
## Режим [A] снимается по прибытии. Если в этот миг своих никто не бил (пауза
## между эшелонами волны), отряд лучников оставался в покое за дальностью лука
## и в бой, начавшийся через минуту в 30-40 м впереди, уже не шёл: в покое
## стрелок с места не сходит (ТЗ 17.09.2026). Отряд ИГРОКА, дошедший по [A],
## остаётся в дозоре до следующего приказа игрока (любой приказ зовёт
## cancel_squad): раз в AM_WATCH_MS тот же поиск, что у поддержки; нашёлся бой
## своих в радиусе — режим [A] взводится заново с точкой «где стою», дальше
## работает обычный такт (подход → линия стрельбы → после боя стоим там же).
## «Защита» ([S]) с места не сходит; отряд, где почти все уже стреляют, не трогаем
const AM_WATCH_MS := 1000
var _watch: Dictionary = {}        # sid -> запись в форме режима (dest, arrived, sup_*)
var _watch_t: int = 0
var watch_rearms: int = 0

func _watch_arm(sid: int) -> void:
	if not _OptSC.am_archer_watch or not _OptSC.am_archer_support:
		return
	var sq: Variant = GameManager.squads.get(sid)
	if sq == null or int((sq as Dictionary).get("faction", -1)) != Constants.FACTION_PLAYER:
		return
	var lead: Unit = _first_alive(sq as Dictionary)
	if lead == null or not _ranged(lead) or not lead.is_combatant() or lead.stat_id == "catapult":
		return
	_watch[sid] = {"dest": Vector3.ZERO, "arrived": true}

func _watch_tick() -> void:
	var now_w: int = Unit.game_ms()
	if now_w < _watch_t:
		return
	_watch_t = now_w + AM_WATCH_MS
	for k in _watch.keys():
		var sid: int = int(k)
		var sq: Variant = GameManager.squads.get(sid)
		if sq == null or _am.has(sid):
			_watch.erase(k)
			continue
		var lead: Unit = _first_alive(sq as Dictionary)
		if lead == null:
			_watch.erase(k)
			continue
		if lead.stance == _UCfgSC.STANCE_DEFENSE:
			continue
		var c2: Vector2 = GameManager.squad_centre_xz(sid)
		if c2 == Vector2.INF:
			continue
		# Почти все уже ведут огонь по цели в дальности — строй не трогаем
		var n := 0
		var busy := 0
		for m in ((sq as Dictionary)["members"] as Array):
			if m == null or not is_instance_valid(m):
				continue
			var mu := m as Unit
			if mu == null or mu.is_dead():
				continue
			n += 1
			if mu.target_lock or mu.player_order_active() or mu.retreating or mu._panicked:
				busy = 100000
				break
			var t = mu.attack_target
			if t != null and is_instance_valid(t) \
					and mu.global_position.distance_to((t as Node3D).global_position) <= mu.attack_range:
				busy += 1
		if n == 0 or busy * 4 >= n * 3:
			continue
		var cpos := Vector3(c2.x, 0.0, c2.y)
		var st: Dictionary = _watch[k]
		st["dest"] = cpos
		st["sup_next"] = 0
		if _support_foe(sid, st, lead, cpos) == null:
			continue
		_watch.erase(k)
		_register_am({sid: true}, cpos, false, false)
		var ne: Variant = _am.get(sid)
		if ne != null:
			(ne as Dictionary)["watch"] = true
		watch_rearms += 1

## Живая цель-боец первого из отряда, кто в бою (для подтягивания стрелков)
var archer_regroups: int = 0
func _engaged_foe(alive: Array) -> Unit:
	for u in alive:
		var un := u as Unit
		if un == null or un.state != Unit.State.ATTACKING:
			continue
		var t = un.attack_target
		# Правило 5: проверка на СЫРОЙ ссылке до приведения
		if t == null or not is_instance_valid(t) or not (t is Unit) or (t as Unit).is_dead():
			continue
		archer_regroups += 1
		return t as Unit
	return null

## ── [A]: МЕЧНИКИ И ДВУРУЧНИКИ СРЫВАЮТСЯ В РЫВОК (ТЗ 18.11.2026, письмо 12) ──
## Марш с боем выдавал цель за 5 м и не «forced»: рывка не было, отряд доходил
## шагом и упирался нос к носу. Враг замечается с рубежа рывка, и в миг, когда
## отряд сворачивает к нему, весь отряд срывается: «Ярость», если куплена и
## готова, иначе облегчённая серия (тот же срыв, что из стены щитов)
var am_rushes: int = 0
func _am_rush(sid: int) -> void:
	var sqv: Variant = GameManager.squads.get(sid)
	if sqv == null:
		return
	var ty: String = String((sqv as Dictionary).get("type", ""))
	if ty != "warrior" and ty != "swordsman":
		return
	var full: bool = GameManager.squad_start_rage(sid, true)
	if not full and _OptSC.ability_cd_strict:
		# ТЗ 19.11.2026, п. 5: облегчённая серия — с тем же откатом 30 с, что у
		# «Ярости»: без него каждый новый враг на марше [A] снова срывал отряд,
		# и он «висел в ярости» весь бой
		var sq: Dictionary = sqv
		var now: int = Unit.game_ms()
		if now < int(sq.get("rage_ready_ms", 0)):
			return
		sq["rage_ready_ms"] = now + int(GameManager.RAGE_ABILITY_COOLDOWN_SEC * 1000.0)
	am_rushes += 1
	for m in ((sqv as Dictionary)["members"] as Array):
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead() and m.has_method("start_wall_charge"):
			m.call("start_wall_charge", full)

func _scan_radius(lead: Unit) -> float:
	var r: float = lead.attack_range * AM_SCAN_MULT + AM_ENGAGE_MARGIN
	if _OptSC.wall_charge_am and (lead.stat_id == "warrior" or lead.stat_id == "swordsman"):
		r = maxf(r, lead.rush_dist() + AM_RUSH_PAD)
	# ── КОННИЦА ЗАМЕЧАЕТ ВРАГА С МЕСТОМ ДЛЯ РАЗГОНА (ТЗ 18.11.2026, п. 4) ─────
	# Пехотные 5 м выдавали цель ближе рубежа разгона: натиск не взводился,
	# отряд упирался «нос к носу» и рубился. С рубежа + запас — разгон, таран, прорыв
	if lead.charge_range > 0.0 and lead.charge_push_mult > 1.0 and _OptSC.am_cav_scan_pad > 0.0:
		r = maxf(r, lead.charge_range + _OptSC.am_cav_scan_pad)
	return clampf(maxf(r, lead.aggro_radius()), 1.0, AM_SCAN_MAX)

## ОДИН СКАН НА ОТРЯД. Ищем ближайшего живого чужого к центру отряда.
## ЗДАНИЯ СЮДА НЕ ПОПАДАЮТ НАМЕРЕННО: Attack-Move — это «иди и дерись с тем,
## кто мешает», а снос построек по дороге превратил бы марш в осаду всякий
## раз, когда путь прошёл мимо чужого сарая
func _scan_enemy(lead: Unit, at: Vector3, radius: float) -> Node3D:
	if GameManager.unit_grid == null:
		return null
	scans += 1
	var foe: Node3D = GameManager.unit_grid.enemy_at(at, radius, lead.faction)
	if foe == null:
		return null
	# Правило 5: проверка на СЫРОЙ ссылке, до приведения типа
	if not is_instance_valid(foe):
		return null
	var fu := foe as Unit
	if fu == null or fu.is_dead():
		return null
	return fu

# ═════════════════════════════════════════════════════════════════════════════
# СЛУЖЕБНОЕ
# ═════════════════════════════════════════════════════════════════════════════

## Отряды выделения: sid -> true. Рабочие и одиночки (sid 0) не в счёт —
## команды строя к ним не относятся
func _selected_squads(sm: Node) -> Dictionary:
	var out: Dictionary = {}
	for u in (sm.selected_units as Array):
		if u == null or not is_instance_valid(u) or not (u is Unit):
			continue
		var un := u as Unit
		if un.is_dead() or un.squad_id <= 0:
			continue
		if un.faction != Constants.FACTION_PLAYER:
			continue
		out[un.squad_id] = true
	return out

func _cancel_for_selection(sm: Node) -> void:
	for sid in _selected_squads(sm):
		cancel_squad(int(sid))

## Все отряды клика grp дошли до своих точек (выбитые и снятые не ждут)
func _group_arrived(grp: int) -> bool:
	for sid in _am.keys():
		var e: Dictionary = _am[sid]
		if int(e.get("grp", -1)) == grp and not bool(e.get("arrived", false)):
			return false
	return true
