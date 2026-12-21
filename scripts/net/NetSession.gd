extends Node
## ═══════════════════════════════════════════════════════════════════════════
## СЕТЕВАЯ СЕССИЯ, ЭТАП 1 — ХОСТ-АВТОРИТЕТ (ТЗ 05.12.2026, perf_config.net_play;
## проект — docs/PROPOSAL_2026-12-03_COOP_HORDE_X5.md)
##
## ХОСТ ведёт всю симуляцию (бой, ИИ, орда, хозяйство) — ровно ту же партию,
## что одиночная. КЛИЕНТ — марионетка: мира не считает (GameManager.net_puppet:
## нет тика армии, урон гаснет, ИИ и постройки стоят), показывает снимки хоста
## и отправляет приказы.
##
## ПОДКЛЮЧЕНИЕ: клиент шлёт «привет» → хост отдаёт СЛЕПОК ПАРТИИ (тот же, что
## сохранение: SaveLoadManager.capture, сжатый) и сетевые номера бойцов и
## построек в порядке строк слепка → клиент поднимает сцену Main из слепка (мир
## пересевается зерном — карта та же) и связывает созданные узлы с номерами.
##
## ПЕРЕСТАНОВКА СТОРОН: у клиента его сторона — FACTION_PLAYER (0), сторона
## хоста — номер клиента (перестановка 0 ↔ c, сама себе обратна). Поэтому HUD,
## туман, выделение и ввод клиента работают без единой правки — для них клиент
## и есть «игрок». В сеть идут номера хоста; клиент переставляет на входе/выходе.
##
## СНИМКИ (net_snap_hz, ненадёжно-упорядоченно): по 15 байт на бойца (номер,
## x/z/y с шагом 5/5/1 см, скорость, состояние, доля здоровья, флаги), только
## изменившиеся с прошлого снимка, ключевой кадр раз в 2 с. ВИДИМОСТЬ: свои и
## союзники — всегда; чужие — если их видит команда клиента (команда хоста —
## туман хоста; другая команда — грубая сетка 8 м от бойцов и построек команды).
## СОБЫТИЯ (надёжно, 4 Гц): рождения, смерти, постройки (новые/здоровье/снос),
## склад клиента. ПРИКАЗЫ клиента: SelectionManager.net_sink → хост переигрывает
## их своим SelectionManager.net_replay (те же пути, что ввод игрока).
## ПИНГИ (G) и ПЕРЕДАЧА РЕСУРСОВ (Shift+G — 100 золота, Ctrl+G — 100 дерева
## союзнику) работают и без сети — с Компьютером-союзником по лобби.
##
## ЭТАП 2 (05.12.2026, вечер; docs/REPORT_2026-12-05_MP_STAGE2.md):
##  • net_cmds — найм/отмена/кузница/сбор/закладка с клиента: GameManager.net_cmd
##    в моделях (Building, Smithy, try_worker_build) → _c_cmd на хосте;
##  • net_sites — площадки (sborn/sprog), очереди найма и кузницы (prod),
##    изученное (rsch); часы и перемирие хоста (clk) — всегда;
##  • net_fx — выстрелы (fire_projectile) и удары (_play_attack_anim) хоста
##    картинкой у клиента (_h_fx, урон 0); снимки режутся под MTU.
## ЧЕГО НЕТ: гарнизона в картинке клиента (укрытый уходит под землю) и посадки/
## выпуска с клиента, стрел башен (мимо fire_projectile), победы у клиента.
const _Opt := preload("res://scripts/perf_config.gd")
const _SL := preload("res://scripts/SaveLoadManager.gd")
const _L := preload("res://scripts/lobby/LobbySetup.gd")
const _Diff := preload("res://scripts/game_difficulty_config.gd")

## 2 — аудит 09.12.2026: строй в приказе, поймы в событиях, перезагрузка хоста
const PROTO := 2
const REC := 15
const KEYFRAME_EVERY := 20
const VIS_CELL := 8.0
const VIS_UNIT_R := 28.0
const VIS_BLD_R := 32.0
## Записей на пакет снимка: 8 + 80×15 = 1208 байт < MTU ENet 1392
const SNAP_CHUNK_RECS := 80

enum Role { NONE, HOST, CLIENT }
var role: int = Role.NONE
var peer: ENetMultiplayerPeer = null
var status: String = ""

# ── общие: сетевые номера ──
var _nid_of: Dictionary = {}     # instance_id → nid
var _node_of: Dictionary = {}    # nid → узел (боец или постройка)
var _next_nid: int = 1

# ── хост ──
var _clients: Dictionary = {}    # peer → {"fac", "ready", "sent": {}, "n"}
var _snap_acc: float = 0.0
var _ev_acc: float = 0.0
var _scan_acc: float = 0.0
var _ev_born: Array = []
var _ev_gone: Array = []
var _ev_bborn: Array = []
var _ev_bgone: Array = []
var _bhp: Dictionary = {}        # nid → последнее отправленное здоровье постройки
var _ev_bhp: Array = []
var _ev_sborn: Array = []        # этап 2: новые площадки
var _ev_sprog: Array = []        # этап 2: ход стройки
var _site_prog: Dictionary = {}  # nid площадки → последний отправленный ход
var _fx_shots := PackedFloat32Array()   # этап 2: выстрелы, по 10 чисел
var _fx_anims := PackedInt32Array()     # этап 2: удары, по 2 числа
var cmds_applied: int = 0
var fx_shots_sent: int = 0
var fx_anims_sent: int = 0
var fx_shots_got: int = 0
var fx_anims_got: int = 0
# Этап 3: болты баллист, гарнизон, исход партии
var _fx_bolts := PackedFloat32Array()   # по 10 чисел: from(3), to(3), dir.xz(2), dur, fac
var bolts_sent: int = 0
var bolts_got: int = 0
var gar_applied: int = 0          # клиент: применено записей гарнизона
var gar_flips: int = 0            # клиент: укрытий/выходов бойцов по снимку
var end_got: int = 0              # клиент: 0 — идёт, 1 — победа, 2 — поражение
var _bolt_helper = null           # клиент: Ballista для полёта болтов (dry)

# ── клиент ──
var my_fac: int = -1             # сторона клиента в номерах хоста
var _bound: bool = false
var _await_load: bool = false
var _w_unids: PackedInt32Array = PackedInt32Array()
var _w_bnids: PackedInt32Array = PackedInt32Array()
var _w_snids: PackedInt32Array = PackedInt32Array()
var _queued_ev: Array = []
var _tgt: Dictionary = {}        # nid → Vector3 (цель интерполяции)
var _vel: Dictionary = {}        # nid → Vector3
var _sid_map: Dictionary = {}    # отряд хоста → отряд клиента
var _snap_seq: int = -1          # номер снимка (снимок режется на пакеты под MTU)
var probe: Node = null

# ── счётчики (стенды, отчёт) ──
var snaps_sent: int = 0
var snaps_got: int = 0
var bytes_sent: int = 0
var bytes_got: int = 0
var recs_sent: int = 0
var recs_got: int = 0
var orders_sent: int = 0
var orders_applied: int = 0
var welcome_bytes: int = 0
var welcome_raw: int = 0
var pings_seen: int = 0
var last_ping: Vector3 = Vector3.INF
var hidden_withheld: int = 0
var events_got: int = 0

static func of(tree: SceneTree) -> Node:
	return tree.root.get_node_or_null("NetSession") if tree != null else null

static func ensure(tree: SceneTree) -> Node:
	var n: Node = of(tree)
	if n == null:
		n = load("res://scripts/net/NetSession.gd").new()
		n.name = "NetSession"
		tree.root.add_child(n)
	return n

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

## Перестановка сторон клиента: 0 ↔ my_fac (сама себе обратна)
func perm(f: int) -> int:
	if role != Role.CLIENT or my_fac <= 0:
		return f
	if f == 0:
		return my_fac
	if f == my_fac:
		return 0
	return f

# ═════════════════════════════════════════════════════════════════════════════
# ЗАПУСК
func host(port: int) -> bool:
	peer = ENetMultiplayerPeer.new()
	var err: int = peer.create_server(port, 3)
	if err != OK:
		status = "хост: порт %d занят (%d)" % [port, err]
		print("[СЕТЬ] ", status)
		return false
	multiplayer.multiplayer_peer = peer
	role = Role.HOST
	multiplayer.peer_connected.connect(_on_peer_in)
	multiplayer.peer_disconnected.connect(_on_peer_out)
	# Этап 2: выстрелы и удары — клиентам картинкой (GameManager.net_tap)
	GameManager.net = self
	GameManager.net_tap = _Opt.net_fx
	status = "хост на порту %d" % port
	# Живой тест двух ПК: адрес хоста в локальной сети — его вводит клиент
	var ips: Array = []
	for a in IP.get_local_addresses():
		var s: String = String(a)
		if s.count(".") == 3 and not s.begins_with("127.") and not s.begins_with("169.254."):
			ips.append(s)
	if not ips.is_empty():
		status += ", адрес: " + ", ".join(ips)
	print("[СЕТЬ] ", status)
	return true

const JOIN_TRIES := 30
var _join_tries: int = 0

## Адрес текущего подключения и признак «обработчики уже подписаны»: повторное
## «Подключиться» после отказа прежде подписывало их второй раз (два привета,
## два повтора подключения на каждый сбой)
var _join_ip: String = ""
var _join_port: int = 0
var _join_wired: bool = false

func join(ip: String, port: int) -> bool:
	peer = ENetMultiplayerPeer.new()
	var err: int = peer.create_client(ip, port)
	if err != OK:
		status = "клиент: не создан (%d)" % err
		print("[СЕТЬ] ", status)
		peer = null
		return false
	multiplayer.multiplayer_peer = peer
	role = Role.CLIENT
	_join_ip = ip
	_join_port = port
	_join_tries = 0
	_closing = false
	if not _join_wired or not _Opt.net_guard:
		_join_wired = true
		multiplayer.connected_to_server.connect(_on_joined)
		multiplayer.connection_failed.connect(_on_join_failed)
		multiplayer.server_disconnected.connect(_on_host_lost)
	status = "подключение к %s:%d…" % [ip, port]
	print("[СЕТЬ] ", status)
	return true

func _on_joined() -> void:
	if role != Role.CLIENT:
		return
	_long_timeout(1)
	status = "подключён к %s:%d" % [_join_ip, _join_port]
	print("[СЕТЬ] ", status)
	_c_hello.rpc_id(1, PROTO)

func _on_join_failed() -> void:
	if role != Role.CLIENT:
		return
	# Хост мог ещё строить мир (10-20 с без опроса сети) — повтор раз в 2 с
	_join_tries += 1
	if _join_tries < JOIN_TRIES:
		status = "нет связи с %s:%d, попытка %d" % [_join_ip, _join_port, _join_tries + 1]
		print("[СЕТЬ] ", status)
		get_tree().create_timer(2.0).timeout.connect(func():
			# подключение сняли, пока ждали повтора, — новый пир не нужен
			if role != Role.CLIENT or _bound:
				return
			peer = ENetMultiplayerPeer.new()
			if peer.create_client(_join_ip, _join_port) == OK:
				multiplayer.multiplayer_peer = peer)
	else:
		status = "нет связи с %s:%d" % [_join_ip, _join_port]
		print("[СЕТЬ] ", status)
		# Подключение не удалось — сессии нет: иначе роль «клиент» оставалась,
		# и кнопки «Создать/Подключиться» не работали до перезапуска игры
		if _Opt.net_cmd_strict and not _bound:
			multiplayer.multiplayer_peer = null
			peer = null
			role = Role.NONE
			_join_tries = 0

func _on_host_lost() -> void:
	if role != Role.CLIENT:
		return
	status = "хост отключился"
	print("[СЕТЬ] ", status)
	if _Opt.net_live and not _closing:
		_leave_to_menu("Связь с хостом потеряна — выход в меню")

## Таймаут пира: клиент строит мир из слепка 10-20 с с остановленным потоком —
## умолчание ENet (5-30 с) рвало связь ровно на загрузке
const PEER_TIMEOUT_MS := 120000

func _long_timeout(id: int) -> void:
	if peer == null:
		return
	var pp: ENetPacketPeer = peer.get_peer(id)
	if pp != null:
		pp.set_timeout(64, PEER_TIMEOUT_MS / 2, PEER_TIMEOUT_MS)

func _on_peer_in(id: int) -> void:
	_long_timeout(id)
	print("[СЕТЬ] клиент %d подключился" % id)

func _on_peer_out(id: int) -> void:
	print("[СЕТЬ] клиент %d отключился" % id)
	var c: Variant = _clients.get(id)
	_clients.erase(id)
	if _Opt.net_live and c is Dictionary and not _closing:
		_notice("Игрок по сети отключился (сторона %d) — его войско стоит" % int((c as Dictionary)["fac"]))

# ═════════════════════════════════════════════════════════════════════════════
# ХОСТ: ПРИВЕТ → СЛЕПОК
@rpc("any_peer", "reliable")
func _c_hello(ver: int) -> void:
	if role != Role.HOST:
		return
	var id: int = _sender()
	if ver != PROTO:
		print("[СЕТЬ] клиент %d: версия протокола %d ≠ %d" % [id, ver, PROTO])
		# Без ответа клиент висел в «подключён» без объяснений
		if _Opt.net_guard and id != _fake_sender:
			_h_reject.rpc_id(id, "версия игры у хоста другая (протокол %d, у вас %d)" % [PROTO, ver])
		return
	# Повторный «привет» того же пира: второй слепок и второй слот ему не положены
	# (прежде занимал ещё одну сторону и заставлял хост снимать слепок заново)
	if _Opt.net_guard and _clients.has(id):
		guard_denied += 1
		print("[СЕТЬ] клиент %d: повторный привет — пропущен" % id)
		return
	var used: Array = []
	for c in _clients.values():
		used.append(int(c["fac"]))
	var fac: int = -1
	for f in _L.remote_player_factions():
		if not used.has(int(f)):
			fac = int(f)
			break
	if fac < 0:
		print("[СЕТЬ] клиент %d: свободного слота «Игрок» в лобби нет" % id)
		if id != _fake_sender:
			_h_reject.rpc_id(id, "в лобби нет свободного слота «Игрок»")
		return
	_clients[id] = {"fac": fac, "ready": false, "sent": {}, "n": 0}
	_send_welcome(id)

## Кто прислал пакет (стендам — подставной отправитель без сети)
func _sender() -> int:
	var id: int = multiplayer.get_remote_sender_id()
	return _fake_sender if id == 0 and _fake_sender != 0 else id

## Сторож сети (ручка net_guard): сколько пакетов отклонено (стендам, журнал связи)
var guard_denied: int = 0

static func _is_num(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and is_finite(float(v))

## Точка мира из пакета: Vector3, конечная, в пределах поля с запасом
static func _is_point(v: Variant) -> bool:
	return v is Vector3 and (v as Vector3).is_finite() and absf((v as Vector3).x) < 2000.0 \
		and absf((v as Vector3).z) < 2000.0 and absf((v as Vector3).y) < 2000.0

static func _is_ids(v: Variant) -> bool:
	return (v is PackedInt32Array and (v as PackedInt32Array).size() <= 8000) or (v is Array and (v as Array).size() <= 8000)

const ORDER_OPS: Array = ["rmb", "amclick", "line", "amline", "world", "halt", "stance", "disband"]

## Приказ клиента годен к переигровке: род известен, списки — списки, точки — точки.
## NaN в точке приказа уезжал в цель хода бойцов и оттуда в ядро армии
func _order_clean(msg: Dictionary) -> bool:
	if not (msg.get("op") is String) or not ORDER_OPS.has(msg["op"]):
		return false
	if msg.has("u") and not _is_ids(msg["u"]):
		return false
	for k in ["pos", "a", "b"]:
		if msg.has(k) and not _is_point(msg[k]):
			return false
	var op: String = msg["op"]
	if (op == "line" or op == "amline") and not (msg.has("a") and msg.has("b")):
		return false
	if op == "world" and not msg.has("pos"):
		return false
	if op == "stance" and not (msg.get("id") is String):
		return false
	if msg.has("pick"):
		var pk: Variant = msg["pick"]
		if not (pk is Dictionary) or not _is_point((pk as Dictionary).get("position", Vector3.ZERO)) \
				or not _is_num((pk as Dictionary).get("t", 0)) or not _is_num((pk as Dictionary).get("score", 0.0)):
			return false
	elif op == "rmb" or op == "amclick":
		if not msg.has("pos"):
			return false
	for k2 in ["fm", "ff"]:
		if msg.has(k2) and not _is_num(msg[k2]):
			return false
	return true

## Команда клиента: поля тех типов, какие ждёт разбор ниже
func _cmd_clean(msg: Dictionary) -> bool:
	if not (msg.get("op") is String):
		return false
	for k in ["b", "i", "sid", "from", "to", "amount", "time"]:
		if msg.has(k) and not _is_num(msg[k]):
			return false
	for k2 in ["name", "id", "m", "kind"]:
		if msg.has(k2) and not (msg[k2] is String):
			return false
	if msg.has("w") and not _is_ids(msg["w"]):
		return false
	if msg.has("pos") and not _is_point(msg["pos"]):
		return false
	if msg.has("cost") and not (msg["cost"] is Dictionary):
		return false
	return true

func _send_welcome(id: int) -> void:
	# Клиент ушёл, пока хост строил мир, — слать некому
	if not _clients.has(id):
		return
	var main: Node = GameManager.main
	if main == null or not is_instance_valid(main):
		get_tree().create_timer(0.5).timeout.connect(_send_welcome.bind(id))
		return
	var state: Dictionary = _SL.capture(main)
	var un := PackedInt32Array()
	for u in _SL.unit_rows(main):
		un.append(_assign(u, false))
	var bn := PackedInt32Array()
	for b in _SL.building_rows(main):
		bn.append(_assign(b, true))
	var sn := PackedInt32Array()
	if _Opt.net_sites:
		for s in _SL.site_rows(main):
			sn.append(_assign(s, true))
			_site_prog[sn[-1]] = float(s.get("progress"))
	# Своя карта едет клиенту в meta слепка (ручка map_net_send; без неё клиент
	# строит мир генератором — только для отладки расхождений)
	if not _Opt.map_net_send and (state.get("meta", {}) as Dictionary).has("custom_map"):
		(state["meta"] as Dictionary).erase("custom_map")
	var raw: PackedByteArray = var_to_bytes({"state": state, "un": un, "bn": bn, "sn": sn,
		"fac": int(_clients[id]["fac"]), "proto": PROTO})
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	welcome_raw = raw.size()
	welcome_bytes = packed.size()
	print("[СЕТЬ] слепок клиенту %d (сторона %d): бойцов %d, построек %d, %d КБ (сжато из %d КБ)" % [
		id, int(_clients[id]["fac"]), un.size(), bn.size(), packed.size() / 1024, raw.size() / 1024])
	if id != _fake_sender:
		_h_welcome.rpc_id(id, packed, raw.size())

func _assign(n: Node, bld: bool) -> int:
	var iid: int = n.get_instance_id()
	var v: Variant = _nid_of.get(iid)
	if v != null:
		return int(v)
	var nid: int = _next_nid
	_next_nid += 1
	_nid_of[iid] = nid
	_node_of[nid] = n
	if bld:
		_bhp[nid] = int((n as Building).current_health)
	return nid

@rpc("any_peer", "reliable")
func _c_ready(units_bound: int, blds_bound: int) -> void:
	if role != Role.HOST:
		return
	var id: int = _sender()
	if _clients.has(id):
		_clients[id]["ready"] = true
		print("[СЕТЬ] клиент %d готов: связано бойцов %d, построек %d" % [id, units_bound, blds_bound])

# ═════════════════════════════════════════════════════════════════════════════
# ХОСТ: ТАКТ
func _physics_process(delta: float) -> void:
	if _Opt.net_stats_sec > 0.0 and role != Role.NONE:
		_stats_tick(delta)
	if role == Role.HOST:
		_host_tick(delta)
	elif role == Role.CLIENT and _bound:
		_client_interp(delta)

func _process(_delta: float) -> void:
	if role == Role.CLIENT and _await_load:
		_client_try_bind()
	if role == Role.CLIENT and _bolt_helper != null:
		_process_bolts(_delta)

## ── ХОСТ ГРУЗИТ СОХРАНЕНИЕ ПОСРЕДИ ПАРТИИ (ручка net_reload) ────────────────
## Сцена хоста пересоздаётся из слепка: прежние номера узлов мертвы. Клиентам —
## «жди новый слепок» (_h_reload), номера с нуля, и тот же путь, что при входе
const RELOAD_SETTLE := 45        # физкадров новой сцены до снятия слепка
var _reloading: bool = false
var _reload_old: int = 0
var _reload_frames: int = 0
var reloads_done: int = 0

func reload_begin() -> void:
	if role != Role.HOST:
		return
	_reloading = true
	_reload_frames = 0
	var mm: Node = GameManager.main
	_reload_old = mm.get_instance_id() if mm != null and is_instance_valid(mm) else 0
	for id in _clients.keys():
		_clients[id] = {"fac": int(_clients[id]["fac"]), "ready": false, "sent": {}, "n": 0}
		if int(id) != _fake_sender:
			_h_reload.rpc_id(int(id))
	_nid_of.clear()
	_node_of.clear()
	_next_nid = 1
	_bhp.clear()
	_site_prog.clear()
	_blv.clear()
	_ev_born = []; _ev_gone = []; _ev_bborn = []; _ev_bgone = []; _ev_bhp = []
	_ev_sborn = []; _ev_sprog = []; _ev_blv = []
	print("[СЕТЬ] хост загружает сохранение: клиентам уйдёт новый слепок")

@rpc("authority", "reliable")
func _h_reload() -> void:
	if role != Role.CLIENT:
		return
	_bound = false
	_await_load = false
	_nid_of.clear()
	_node_of.clear()
	_tgt.clear()
	_vel.clear()
	_sid_map.clear()
	_queued_ev.clear()
	_vet_wait.clear()
	_snap_seq = -1
	end_got = 0
	_bolt_helper = null
	_notice("Хост загружает сохранение — ждём новый мир")

func _host_tick(delta: float) -> void:
	if _reloading:
		var mm: Node = GameManager.main
		if mm == null or not is_instance_valid(mm) or mm.get_instance_id() == _reload_old or not mm.is_inside_tree():
			_reload_frames = 0
			return
		_reload_frames += 1
		if _reload_frames < RELOAD_SETTLE:
			return
		_reloading = false
		reloads_done += 1
		for id in _clients.keys():
			_send_welcome(int(id))
		return
	var any_ready: bool = false
	for c in _clients.values():
		if bool(c["ready"]):
			any_ready = true
	if GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	if _Opt.net_live and not _addr_shown and GameManager.main.get("hud") != null:
		_addr_shown = true
		_notice("Сетевая партия: " + status)
	if _clients.is_empty():
		return
	_scan_acc += delta
	if _scan_acc >= 0.25:
		_scan_acc = 0.0
		_host_scan()
	if not any_ready:
		return
	_ev_acc += delta
	if _ev_acc >= 0.25:
		_ev_acc = 0.0
		_host_events()
	_snap_acc += delta
	if _snap_acc >= 1.0 / maxf(_Opt.net_snap_hz, 1.0):
		_snap_acc = 0.0
		for id in _clients:
			if bool(_clients[id]["ready"]):
				_host_snap(int(id))
		_fx_shots = PackedFloat32Array()
		_fx_anims = PackedInt32Array()
		_fx_bolts = PackedFloat32Array()

## Новые и выбывшие бойцы и постройки (номера раздаются здесь)
func _host_scan() -> void:
	var tree := get_tree()
	for f in Constants.battle_factions():
		for u in tree.get_nodes_in_group(Constants.unit_group(int(f))):
			if not is_instance_valid(u) or (u as Unit).is_dead():
				continue
			if _nid_of.has(u.get_instance_id()):
				continue
			var nid: int = _assign(u, false)
			var un := u as Unit
			var sq: Variant = GameManager.squads.get(un.squad_id)
			_ev_born.append([nid, String(un.stat_id), int(un.faction), int(un.squad_id),
				String((sq as Dictionary).get("type", "")) if sq is Dictionary else "", un.position, float(un.current_health)])
		for b in tree.get_nodes_in_group(Constants.building_group(int(f))):
			if not is_instance_valid(b) or (b as Building).is_dead():
				continue
			if _nid_of.has(b.get_instance_id()):
				continue
			# Площадка — не здание (building_id пуст): её ведёт ветка ниже
			if String((b as Building).building_id) == "":
				continue
			var bn: int = _assign(b, true)
			_ev_bborn.append([bn, String((b as Building).building_id), int((b as Building).faction),
				(b as Building).global_position, float((b as Building).current_health)])
	if _Opt.net_sites:
		for s in tree.get_nodes_in_group("construction_sites"):
			if not is_instance_valid(s) or (s as Node).is_queued_for_deletion() or String(s.get("target_id")) == "":
				continue
			var sid: int = 0
			var sv: Variant = _nid_of.get(s.get_instance_id())
			if sv == null:
				sid = _assign(s, true)
				var sb := s as Building
				_ev_sborn.append([sid, String(s.get("target_id")), String(s.get("target_name")), int(sb.faction),
					sb.global_position, float(s.get("build_time")), float(s.get("progress")), s.get("build_size"),
					float(sb.current_health), bool(s.get("self_building"))])
				_site_prog[sid] = float(s.get("progress"))
			else:
				sid = int(sv)
				var pr: float = float(s.get("progress"))
				if absf(pr - float(_site_prog.get(sid, -1.0))) >= 0.005:
					_site_prog[sid] = pr
					_ev_sprog.append([sid, pr])
	var drop: Array = []
	for nid in _node_of:
		var n: Variant = _node_of[nid]
		var gone: bool = n == null or not is_instance_valid(n)
		if not gone:
			gone = (n as Node).call("is_dead")
		if gone:
			drop.append(nid)
	for nid in drop:
		_site_prog.erase(nid)
		if _bhp.has(nid):
			_ev_bgone.append(int(nid))
			_bhp.erase(nid)
		else:
			_ev_gone.append(int(nid))
		_node_of.erase(nid)
	# ключи _nid_of по iid выбывших — подчищаем
	if not drop.is_empty():
		var alive: Dictionary = {}
		for nid in _node_of:
			alive[nid] = true
		for iid in _nid_of.keys():
			if not alive.has(_nid_of[iid]):
				_nid_of.erase(iid)
	# здоровье построек
	for nid in _bhp:
		var b: Variant = _node_of.get(nid)
		if b == null or not is_instance_valid(b):
			continue
		var hp: int = int((b as Building).current_health)
		if hp != int(_bhp[nid]):
			_bhp[nid] = hp
			_ev_bhp.append([int(nid), hp])
		# Ступени обороны, укрепления и баллисты (ТЗ 07.12.2026 вечер, п. 12)
		if _Opt.roof_upgrade and b is Castle:
			var code: int = _blv_code(b)
			if code != int(_blv.get(nid, 0)):
				_blv[nid] = code
				_ev_blv.append([int(nid), code])

var _blv: Dictionary = {}
var _ev_blv: Array = []
var blv_applied: int = 0               # стендам
static func _blv_code(b: Node) -> int:
	var d: int = int(b.get("def_level")) if b.get("def_level") != null else 0
	var f: int = int(b.get("fort_level")) if b.get("fort_level") != null else 0
	var bl: int = 0
	if b.has_method("ballista_installed") and bool(b.call("ballista_installed")):
		bl = int(b.get("ballista_level")) + 1
	# Род башни (лучники/баллиста) — панель клиента показывает свои улучшения
	var tk: int = 0
	if _Opt.net_guard and b.get("tower_kind") != null:
		tk = TOWER_KINDS.find(String(b.get("tower_kind"))) + 1
	return d + f * 8 + bl * 64 + tk * 4096

const TOWER_KINDS: Array = ["archers", "ballista"]

func _blv_apply(b: Node, code: int) -> void:
	var d: int = code & 7
	var f: int = (code >> 3) & 7
	var bl: int = (code >> 6) & 63
	var tk: int = (code >> 12) & 3
	if tk > 0 and tk <= TOWER_KINDS.size() and b.get("tower_kind") != null:
		b.set("tower_kind", String(TOWER_KINDS[tk - 1]))
	if b.has_method("def_apply") and int(b.get("def_level")) != d:
		b.call("def_apply", d, false)
	if b.has_method("fort_apply") and int(b.get("fort_level")) != f:
		b.call("fort_apply", f)
	if b.has_method("ballista_apply"):
		var has_b: bool = bool(b.call("ballista_installed"))
		if (bl > 0) != has_b or (bl > 0 and int(b.get("ballista_level")) != bl - 1):
			b.call("ballista_apply", bl > 0, maxi(bl - 1, 0))
	blv_applied += 1

func _host_events() -> void:
	var base: Dictionary = {}
	if not _ev_blv.is_empty():
		base["blv"] = _ev_blv
		_ev_blv = []
	if not _ev_born.is_empty(): base["born"] = _ev_born
	if not _ev_gone.is_empty(): base["gone"] = _ev_gone
	if not _ev_bborn.is_empty(): base["bborn"] = _ev_bborn
	if not _ev_bgone.is_empty(): base["bgone"] = _ev_bgone
	if not _ev_bhp.is_empty(): base["bhp"] = _ev_bhp
	if not _ev_sborn.is_empty(): base["sborn"] = _ev_sborn
	if not _ev_sprog.is_empty(): base["sprog"] = _ev_sprog
	var m: Node = GameManager.main
	base["clk"] = [float(m.call("game_clock")) if m.has_method("game_clock") else 0.0,
		GameManager.truce_enabled(), GameManager.goblin_war_declared]
	# Состояние мира (этап 4) — раз в WORLD_EVERY событий: жилы, ветеранство, реликвии
	_world_n += 1
	var world_due: bool = _world_n % WORLD_EVERY == 0
	if world_due:
		_world_res = _SL._capture_res_nodes(m)
		_world_relics = GameManager.relic_mgr().capture()
	for id in _clients:
		var c: Dictionary = _clients[id]
		if not bool(c["ready"]):
			# Клиент ещё строит мир из слепка (10-20 с), а события уходят готовым и
			# стираются: рождённые и павшие за это время он не узнал бы никогда.
			# Копятся ему отдельно и уходят первыми, когда он доложит готовность
			if _Opt.net_guard and base.size() > 1:
				if not c.has("backlog"):
					c["backlog"] = []
				if (c["backlog"] as Array).size() < BACKLOG_MAX:
					var keep: Dictionary = base.duplicate()
					keep.erase("clk")
					(c["backlog"] as Array).append(var_to_bytes(keep))
			continue
		if c.has("backlog"):
			for pkt in (c["backlog"] as Array):
				bytes_sent += (pkt as PackedByteArray).size()
				backlog_sent += 1
				if int(id) != _fake_sender:
					_h_events.rpc_id(int(id), pkt)
			c.erase("backlog")
		var ev: Dictionary = base.duplicate()
		if _Opt.map_flood_sync:
			var fl: Variant = _CWorldN.flood
			if fl != null and is_instance_valid(fl):
				var zm: int = int((fl as Node).call("state_mask"))
				if int(c.get("w_zf", -1)) != zm:
					c["w_zf"] = zm
					ev["zf"] = zm
		if _Opt.net_sites:
			_host_mirror(c, ev)
		if _Opt.net_garrison:
			_host_garrison(c, ev)
		if _Opt.net_world and world_due:
			_host_world(c, ev, m)
		if _Opt.net_end:
			var oc: int = _outcome_for(int(c["fac"]))
			if oc != int(c.get("end", 0)):
				c["end"] = oc
				ev["end"] = oc
		var res: Dictionary = {}
		for t in [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE, Constants.RESOURCE_FOOD]:
			res[int(t)] = ResourceManager.get_amount(int(c["fac"]), int(t))
		ev["res"] = res
		var data: PackedByteArray = var_to_bytes(ev)
		bytes_sent += data.size()
		last_event = ev
		if int(id) != _fake_sender:
			_h_events.rpc_id(int(id), data)
	_ev_born = []
	_ev_gone = []
	_ev_bborn = []
	_ev_bgone = []
	_ev_bhp = []
	_ev_sborn = []
	_ev_sprog = []

const _CWorldN := preload("res://scripts/map/CustomWorld.gd")
const BACKLOG_MAX := 600          # 150 с загрузки клиента при такте событий 0.25 с
var backlog_sent: int = 0         # стендам
var last_event: Dictionary = {}   # стендам: последнее событие, собранное клиенту

## ── ЭТАП 4 (ТЗ 09.12.2026, ручка net_world): СОСТОЯНИЕ МИРА КЛИЕНТУ ──────────
## Выработка жил и вырубка, ветеранство отрядов, реликвии. Шлётся только
## изменившееся с прошлой отправки ЭТОМУ клиенту; первый раз — всё целиком
const WORLD_EVERY := 4            # раз в секунду (такт событий 0.25 с)
var _world_n: int = 0
var _world_res: Dictionary = {}
var _world_relics: Dictionary = {}
var world_res_sent: int = 0       # стендам: записей жил отправлено
var world_vet_sent: int = 0
var world_relic_sent: int = 0
var world_res_got: int = 0        # клиент: записей жил применено
var world_vet_got: int = 0
var world_relic_got: int = 0
var world_cmds: int = 0           # хост: команд trade/vet исполнено
var _fake_sender: int = 0         # только стендам
var _vet_wait: Dictionary = {}    # клиент: отряд хоста ещё не родился → строка ждёт

func _host_world(c: Dictionary, ev: Dictionary, _m: Node) -> void:
	if not c.has("w_rn"):
		c["w_rn"] = {}
		c["w_mn"] = {}
		c["w_gone"] = 0
		c["w_vt"] = {}
		c["w_rl"] = 0
	# ── жилы и деревья ──
	var rn: Dictionary = c["w_rn"]
	var pos: PackedFloat32Array = _world_res.get("pos", PackedFloat32Array())
	var left: PackedFloat32Array = _world_res.get("left", PackedFloat32Array())
	var o_pos := PackedFloat32Array()
	var o_left := PackedFloat32Array()
	for i in range(left.size()):
		var k := Vector2i(roundi(pos[i * 2] * 4.0), roundi(pos[i * 2 + 1] * 4.0))
		var lv: int = roundi(left[i])
		if int(rn.get(k, -1)) == lv:
			continue
		rn[k] = lv
		o_pos.append(pos[i * 2]); o_pos.append(pos[i * 2 + 1])
		o_left.append(left[i])
	var mn: Dictionary = c["w_mn"]
	var o_mines: Array = []
	for md in _world_res.get("mines", []):
		var cc: Vector3 = (md as Dictionary)["c"]
		var mk := Vector2i(roundi(cc.x), roundi(cc.z))
		var st: int = roundi(float((md as Dictionary)["stock"]))
		if int(mn.get(mk, -1)) == st:
			continue
		mn[mk] = st
		o_mines.append(md)
	var gone: PackedFloat32Array = _world_res.get("gone", PackedFloat32Array())
	var g0: int = int(c["w_gone"])
	var o_gone: PackedFloat32Array = gone.slice(g0) if gone.size() > g0 else PackedFloat32Array()
	c["w_gone"] = gone.size()
	if not o_left.is_empty() or not o_mines.is_empty() or not o_gone.is_empty():
		ev["resn"] = {"pos": o_pos, "left": o_left, "mines": o_mines, "gone": o_gone}
		world_res_sent += o_left.size() + o_mines.size() + o_gone.size() / 2
	# ── ветеранство отрядов ──
	var vt: Dictionary = c["w_vt"]
	var rows: Array = []
	for sid in GameManager.squads:
		var sq: Dictionary = GameManager.squads[sid]
		if int(sq.get("kills", 0)) == 0 and int(sq.get("level", 0)) == 0 and not vt.has(sid):
			continue
		var row: Array = [int(sid), int(sq.get("kills", 0)), int(sq.get("level", 0)), int(sq.get("pending", 0)),
			sq.get("chosen", []), (sq.get("abilities", {}) as Dictionary).keys(), bool(sq.get("elite", false)),
			int(sq.get("elite_lvl", 0)), int(sq.get("legend_extra", 0)), sq.get("bonuses", {})]
		var h: int = hash(row)
		if int(vt.get(sid, 0)) == h:
			continue
		vt[sid] = h
		rows.append(row)
	if not rows.is_empty():
		ev["vet"] = rows
		world_vet_sent += rows.size()
	# ── реликвии: носитель и уровень; точка — только у лежащей ──
	var sig: Array = [roundi(float(_world_relics.get("pool", 0.0)))]
	for e in _world_relics.get("list", []):
		var d: Dictionary = e
		sig.append([int(d.get("level", 1)), int(d.get("squad", 0)),
			Vector2i(roundi(float(d.get("x", 0.0))), roundi(float(d.get("z", 0.0)))) if int(d.get("squad", 0)) == 0 else Vector2i.ZERO])
	var rh: int = hash(sig)
	if rh != int(c["w_rl"]):
		c["w_rl"] = rh
		ev["relics"] = _world_relics
		world_relic_sent += 1

func _apply_stage4(ev: Dictionary, main: Node) -> void:
	var rn: Variant = ev.get("resn")
	if rn is Dictionary:
		_SL._restore_res_nodes(main, rn)
		world_res_got += (rn.get("left", PackedFloat32Array()) as PackedFloat32Array).size() + (rn.get("mines", []) as Array).size() \
			+ (rn.get("gone", PackedFloat32Array()) as PackedFloat32Array).size() / 2
	for r in ev.get("vet", []):
		_vet_wait[int(r[0])] = r
	for hs in _vet_wait.keys():
		var ls: Variant = _sid_map.get(int(hs))
		if ls == null or not GameManager.squads.has(int(ls)):
			continue
		var r: Array = _vet_wait[hs]
		_vet_wait.erase(hs)
		var sq: Dictionary = GameManager.squads[int(ls)]
		sq["kills"] = int(r[1])
		sq["level"] = int(r[2])
		sq["pending"] = int(r[3])
		sq["chosen"] = (r[4] as Array).duplicate()
		var ab: Dictionary = {}
		for k in r[5]:
			ab[String(k)] = true
		sq["abilities"] = ab
		if bool(r[6]):
			sq["elite"] = true
			sq["elite_lvl"] = maxi(1, int(r[7]))
		if int(r[8]) > 0:
			sq["legend_extra"] = int(r[8])
		sq["bonuses"] = (r[9] as Dictionary).duplicate()
		GameManager.squads_version += 1
		GameManager.refresh_squad_banner(int(ls))
		world_vet_got += 1
	var rl: Variant = ev.get("relics")
	if rl is Dictionary:
		GameManager.relic_mgr().restore(rl, _sid_map)
		world_relic_got += 1

## Этап 2: очереди найма/кузницы построек клиента и изученное — его HUD.
## Только изменившееся с прошлого события
func _host_mirror(c: Dictionary, ev: Dictionary) -> void:
	var fac: int = int(c["fac"])
	if not c.has("pq"):
		c["pq"] = {}
		c["rh"] = 0
	var pq: Dictionary = c["pq"]
	var out: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
		if not is_instance_valid(b) or String((b as Building).building_id) == "":
			continue
		var nv: Variant = _nid_of.get(b.get_instance_id())
		if nv == null:
			continue
		var bb := b as Building
		var row: Array = [int(nv), bb.production_queue, bb._production_timer]
		if b is Smithy:
			var sm := b as Smithy
			row.append_array([sm.research_id, sm.research_time, sm.research_timer, sm.research_queue])
		var h: int = hash(row)
		if int(pq.get(int(nv), 0)) == h:
			continue
		pq[int(nv)] = h
		out.append(row)
	if not out.is_empty():
		ev["prod"] = out
	var done: Array = (GameManager.researched.get(fac, {}) as Dictionary).keys()
	var going: Array = (GameManager.researching.get(fac, {}) as Dictionary).keys()
	var rh: int = hash([done, going])
	if rh != int(c["rh"]):
		c["rh"] = rh
		ev["rsch"] = [done, going]

## Видимость для команды клиента, чья команда — не команда хоста: грубая сетка
func _team_vis_grid(team: Array) -> Dictionary:
	var src: Dictionary = {}
	var tree := get_tree()
	for f in team:
		for u in tree.get_nodes_in_group(Constants.unit_group(int(f))):
			if is_instance_valid(u):
				var p: Vector3 = (u as Node3D).position
				src[Vector2i(floori(p.x / VIS_CELL), floori(p.z / VIS_CELL))] = VIS_UNIT_R
		for b in tree.get_nodes_in_group(Constants.building_group(int(f))):
			if is_instance_valid(b):
				var q: Vector3 = (b as Node3D).global_position
				src[Vector2i(floori(q.x / VIS_CELL), floori(q.z / VIS_CELL))] = VIS_BLD_R
	var lit: Dictionary = {}
	for k in src:
		var r: int = int(ceil(float(src[k]) / VIS_CELL))
		var c: Vector2i = k
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if dx * dx + dz * dz <= r * r + r:
					lit[Vector2i(c.x + dx, c.y + dz)] = true
	return lit

func _host_snap(id: int) -> void:
	var c: Dictionary = _clients[id]
	var fac: int = int(c["fac"])
	c["n"] = int(c["n"]) + 1
	var sent: Dictionary = c["sent"]
	if int(c["n"]) % KEYFRAME_EVERY == 0:
		sent.clear()
	var team: Array = [fac]
	for f in Constants.battle_factions():
		if int(f) != fac and Constants.allied(fac, int(f)):
			team.append(int(f))
	var host_team: bool = fac == Constants.FACTION_PLAYER or Constants.allied(Constants.FACTION_PLAYER, fac)
	var lit: Dictionary = {} if host_team else _team_vis_grid(team)
	var data := PackedByteArray()
	data.resize(8 + _node_of.size() * REC)
	var off: int = 8
	var n: int = 0
	for nid in _node_of:
		if _bhp.has(nid):
			continue
		var u: Variant = _node_of[nid]
		if u == null or not is_instance_valid(u):
			continue
		var un := u as Unit
		if un.is_dead():
			continue
		var p: Vector3 = un.position
		if not team.has(int(un.faction)):
			var vis: bool
			if host_team:
				vis = GameManager.fog_lit_at(p.x, p.z)
			else:
				vis = lit.has(Vector2i(floori(p.x / VIS_CELL), floori(p.z / VIS_CELL)))
			if not vis:
				hidden_withheld += 1
				continue
		var xq: int = clampi(int(round(p.x * 20.0)), -32767, 32767)
		var zq: int = clampi(int(round(p.z * 20.0)), -32767, 32767)
		var yq: int = clampi(int(round(p.y * 100.0)), -32767, 32767)
		var hq: int = clampi(int(round(un.current_health / maxf(un.max_health, 1.0) * 255.0)), 0, 255)
		var fl: int = 1 if un.garrisoned else 0
		var key: int = (xq & 0xFFFF) | ((zq & 0xFFFF) << 16) | (int(un.state) << 32) | (hq << 40) | (fl << 48)
		var prev: Variant = sent.get(nid)
		if prev != null and int(prev) == key:
			continue
		sent[nid] = key
		data.encode_u32(off, int(nid))
		data.encode_s16(off + 4, xq)
		data.encode_s16(off + 6, zq)
		data.encode_s16(off + 8, yq)
		data.encode_s8(off + 10, clampi(int(round(un.velocity.x * 4.0)), -127, 127))
		data.encode_s8(off + 11, clampi(int(round(un.velocity.z * 4.0)), -127, 127))
		data.encode_u8(off + 12, int(un.state) & 0xFF)
		data.encode_u8(off + 13, hq)
		data.encode_u8(off + 14, fl)
		off += REC
		n += 1
	snaps_sent += 1
	recs_sent += n
	# Нарезка под MTU (живой запуск 05.12: снимок 3.5 КБ одним ненадёжным
	# пакетом — ENet дробит его, и потеря любого куска теряет весь снимок).
	# Записи независимы — каждый кусок клиент применяет сам по себе
	var i0: int = 0
	while i0 < n or (n == 0 and i0 == 0):
		var cnt: int = mini(SNAP_CHUNK_RECS, n - i0)
		var part := PackedByteArray()
		part.resize(8)
		part.encode_u32(0, cnt)
		part.encode_u32(4, int(c["n"]))
		if cnt > 0:
			part.append_array(data.slice(8 + i0 * REC, 8 + (i0 + cnt) * REC))
		bytes_sent += part.size()
		_h_snap.rpc_id(id, part)
		i0 += maxi(cnt, 1)
		if n == 0:
			break
	if _Opt.net_fx:
		_host_fx(id, team, host_team, lit)
	if _Opt.net_tower_fx and not _fx_bolts.is_empty():
		_host_bolts(id, team, host_team, lit)

# ═════════════════════════════════════════════════════════════════════════════
# КЛИЕНТ: СЛЕПОК → СЦЕНА → СВЯЗЬ НОМЕРОВ
@rpc("authority", "reliable")
func _h_reject(why: String) -> void:
	status = "хост отказал: " + why
	print("[СЕТЬ] ", status)
	# Отказ — сессии нет: иначе роль «клиент» оставалась и «Подключиться» молчало
	if _Opt.net_guard and role == Role.CLIENT and not _bound:
		abort_join()

## Клиент: снять несостоявшееся подключение (узел сессии остаётся — статус читает меню)
func abort_join() -> void:
	if role != Role.CLIENT or _bound:
		return
	# роль снимается ДО закрытия пира: закрытие может прислать «хост отключился»
	role = Role.NONE
	if peer != null:
		peer.close()
	multiplayer.multiplayer_peer = null
	peer = null
	_await_load = false
	_join_tries = 0
	if menu_net_play:
		_Opt.net_play = false
		menu_net_play = false

@rpc("authority", "reliable")
func _h_welcome(packed: PackedByteArray, raw_size: int) -> void:
	# Слепок ждёт только клиент, ещё не поднявший мир: второй слепок посреди
	# партии перезапустил бы сцену
	if _Opt.net_guard and (role != Role.CLIENT or _bound or _await_load):
		guard_denied += 1
		return
	if _Opt.net_guard and (raw_size <= 0 or raw_size > WELCOME_RAW_MAX):
		print("[СЕТЬ] слепок не читается (размер %d)" % raw_size)
		return
	var raw: PackedByteArray = packed.decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	var d: Variant = bytes_to_var(raw) if not raw.is_empty() else null
	if not (d is Dictionary):
		print("[СЕТЬ] слепок не читается")
		return
	if _Opt.net_guard and not (_is_num((d as Dictionary).get("fac")) and (d as Dictionary).get("state") is Dictionary
			and (d as Dictionary).get("un") is PackedInt32Array and (d as Dictionary).get("bn") is PackedInt32Array):
		print("[СЕТЬ] слепок не читается (нет полей)")
		return
	welcome_bytes = packed.size()
	welcome_raw = raw_size
	my_fac = int(d["fac"])
	var state: Dictionary = d["state"]
	_w_unids = d["un"]
	_w_bnids = d["bn"]
	_w_snids = d.get("sn", PackedInt32Array())
	_permute_state(state)
	print("[СЕТЬ] слепок получен: %d КБ, моя сторона у хоста %d" % [packed.size() / 1024, my_fac])
	GameManager.net_puppet = true
	GameManager.pending_load = state
	var meta: Dictionary = state.get("meta", {})
	_Diff.set_current(String(meta.get("difficulty", _Diff.DEFAULT)))
	_SL.last_made_units = []
	_SL.last_made_buildings = []
	_SL.last_made_sites = []
	_await_load = true
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/Main.tscn")

const WELCOME_RAW_MAX := 256 * 1024 * 1024

## Слепок хоста → номера клиента: 0 ↔ my_fac во всех полях сторон
func _permute_state(st: Dictionary) -> void:
	var u: Variant = st.get("units")
	if u is Dictionary and (u as Dictionary).has("faction"):
		var col: PackedInt32Array = (u as Dictionary)["faction"]
		for i in col.size():
			col[i] = perm(col[i])
		(u as Dictionary)["faction"] = col
	for key in ["squads", "buildings", "sites"]:
		var arr: Variant = st.get(key)
		if arr is Array:
			for r in (arr as Array):
				if r is Dictionary and (r as Dictionary).has("faction"):
					(r as Dictionary)["faction"] = perm(int((r as Dictionary)["faction"]))
	for key in ["resources", "research", "keep_vet", "keep_vet_research", "eco", "eco_research"]:
		var dct: Variant = st.get(key)
		if dct is Dictionary:
			var out: Dictionary = {}
			for k in (dct as Dictionary):
				var kk: Variant = k
				if typeof(k) == TYPE_INT or (typeof(k) == TYPE_STRING and String(k).is_valid_int()):
					kk = perm(int(k))
				out[kk] = (dct as Dictionary)[k]
			st[key] = out
	# Лобби: слот клиента становится «первым Игроком» (сторона 0), слот хоста —
	# на его место (сторона my_fac): записи слотов меняются местами целиком
	var meta: Dictionary = st.get("meta", {})
	var lb: Variant = meta.get("lobby")
	if lb is Array:
		_L.restore(lb)
		var si_me: int = _L.slot_of_faction(my_fac)
		var si_host: int = _L.slot_of_faction(0)
		if si_me >= 0 and si_host >= 0:
			var a: Array = (lb as Array).duplicate(true)
			var tmp: Variant = a[si_me]
			a[si_me] = a[si_host]
			a[si_host] = tmp
			meta["lobby"] = a

func _client_try_bind() -> void:
	var main: Node = GameManager.main
	if main == null or not is_instance_valid(main) or _SL.last_made_units.is_empty():
		return
	_await_load = false
	var made: Array = _SL.last_made_units
	var nu: int = 0
	for i in mini(made.size(), _w_unids.size()):
		var n: Variant = made[i]
		if n != null and is_instance_valid(n):
			_bind(n, _w_unids[i])
			nu += 1
	var nb: int = 0
	var mb: Array = _SL.last_made_buildings
	for i in mini(mb.size(), _w_bnids.size()):
		var b: Variant = mb[i]
		if b != null and is_instance_valid(b):
			_bind(b, _w_bnids[i])
			nb += 1
	var ms: Array = _SL.last_made_sites
	for i in mini(ms.size(), _w_snids.size()):
		var st: Variant = ms[i]
		if st != null and is_instance_valid(st):
			_bind(st, _w_snids[i])
	_sid_map = _SL.last_sid_map.duplicate()
	_freeze_world(main)
	var sm: Variant = main.get("selection_manager")
	if sm != null and is_instance_valid(sm):
		(sm as Node).set("net_sink", _send_order)
	_bound = true
	print("[СЕТЬ] мир клиента связан: бойцов %d из %d, построек %d из %d" % [nu, _w_unids.size(), nb, _w_bnids.size()])
	_c_ready.rpc_id(1, nu, nb)
	for ev in _queued_ev:
		_apply_events(ev)
	_queued_ev.clear()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("net_probe=") and (probe == null or not is_instance_valid(probe)):
			var sc: Script = load(a.substr(10))
			if sc != null:
				probe = sc.new()
				probe.set("net", self)
				add_child(probe)

func _bind(n: Node, nid: int) -> void:
	_nid_of[n.get_instance_id()] = nid
	_node_of[nid] = n
	if n is Unit:
		(n as Unit).set_tick(false)
	_next_nid = maxi(_next_nid, nid + 1)

## Клиент мира не считает: ИИ всех сторон и орды, постройки (найм, башни) — стоп
func _freeze_world(main: Node) -> void:
	for ch in main.get_children():
		var nm: String = String(ch.name)
		var scr: Script = ch.get_script()
		var path: String = scr.resource_path if scr != null else ""
		if nm.contains("AI") or nm.contains("Director") or nm.contains("Commander") \
				or path.contains("/ai/") or path.contains("/goblin/") or path.contains("Lair"):
			ch.set_process(false)
			ch.set_physics_process(false)
	for f in Constants.battle_factions():
		for b in get_tree().get_nodes_in_group(Constants.building_group(int(f))):
			if is_instance_valid(b):
				(b as Node).set_process(false)
				(b as Node).set_physics_process(false)

@rpc("authority", "unreliable_ordered")
func _h_snap(data: PackedByteArray) -> void:
	if not _bound:
		return
	if data.size() < 8:
		return
	var seq: int = data.decode_u32(4)
	if seq != _snap_seq:
		_snap_seq = seq
		snaps_got += 1
	bytes_got += data.size()
	var n: int = mini(data.decode_u32(0), (data.size() - 8) / REC)
	var off: int = 8
	GameManager.net_applying = true
	for _i in n:
		var nid: int = data.decode_u32(off)
		var node: Variant = _node_of.get(nid)
		if node != null and is_instance_valid(node) and node is Unit:
			var u := node as Unit
			var p := Vector3(float(data.decode_s16(off + 4)) / 20.0, float(data.decode_s16(off + 8)) / 100.0,
				float(data.decode_s16(off + 6)) / 20.0)
			var fl: int = data.decode_u8(off + 14)
			if _Opt.net_garrison:
				if ((fl & 1) != 0) != u.garrisoned:
					_client_garrison_flip(u, (fl & 1) != 0)
			elif (fl & 1) != 0:
				p.y = -60.0
			_tgt[nid] = p
			_vel[nid] = Vector3(float(data.decode_s8(off + 10)) / 4.0, 0.0, float(data.decode_s8(off + 11)) / 4.0)
			var st: int = data.decode_u8(off + 12)
			if not u.is_dead() and st != int(Unit.State.DEAD) and st != u.state:
				u.state = st
			var hp: float = float(data.decode_u8(off + 13)) / 255.0 * u.max_health
			if absf(hp - u.current_health) > u.max_health * 0.004 + 0.01:
				u.current_health = hp
				if u._soa >= 0:
					GameManager.army.set_hp(u._soa, hp, u.max_health)
			recs_got += 1
		off += REC
	GameManager.net_applying = false

## Плавный ход к цели снимка (снимки 10 Гц, физика 60)
func _client_interp(delta: float) -> void:
	var done: Array = []
	for nid in _tgt:
		var node: Variant = _node_of.get(nid)
		if node == null or not is_instance_valid(node):
			done.append(nid)
			continue
		var u := node as Unit
		if u.is_dead():
			done.append(nid)
			continue
		var t: Vector3 = _tgt[nid]
		var p: Vector3 = u.position
		var d: Vector3 = t - p
		var dist: float = d.length()
		var v: Vector3 = _vel.get(nid, Vector3.ZERO)
		if dist < 0.02 or dist > 12.0:
			p = t
			done.append(nid)
		else:
			var step: float = maxf(v.length() * 1.15, dist * 8.0) * delta
			p += d * minf(1.0, step / dist)
		u.position = p
		u.velocity = v if dist >= 0.02 else Vector3.ZERO
		if u._soa >= 0:
			GameManager.army.write_pose(u._soa, p, u.velocity, u.state)
	for nid in done:
		_tgt.erase(nid)

@rpc("authority", "reliable")
func _h_events(data: PackedByteArray) -> void:
	var ev: Variant = bytes_to_var(data)
	if not (ev is Dictionary):
		return
	bytes_got += data.size()
	if not _bound:
		_queued_ev.append(ev)
		return
	_apply_events(ev)

func _apply_events(ev: Dictionary) -> void:
	events_got += 1
	var main: Node = GameManager.main
	if main == null or not is_instance_valid(main):
		return
	for r in ev.get("born", []):
		var nid: int = int(r[0])
		if _node_of.has(nid):
			continue
		var scene: PackedScene = Building.PRELOAD_SCENES.get(String(r[1]))
		if scene == null:
			continue
		var u: Unit = scene.instantiate()
		u.faction = perm(int(r[2]))
		main.world_add(u)
		u.global_position = r[5]
		u.sync_row()
		var hs: int = int(r[3])
		if hs > 0:
			var ls: Variant = _sid_map.get(hs)
			if ls == null or not GameManager.squads.has(int(ls)):
				ls = GameManager.new_squad(u.faction, String(r[4]) if String(r[4]) != "" else String(r[1]))
				_sid_map[hs] = ls
			GameManager.add_to_squad(int(ls), u)
		u.current_health = minf(float(r[6]), u.max_health)
		_bind(u, nid)
	GameManager.net_applying = true
	for nid in ev.get("gone", []):
		var n: Variant = _node_of.get(int(nid))
		if n != null and is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			(n as Unit).take_damage((n as Unit).max_health * 1000.0 + 1e6, null)
		_node_of.erase(int(nid))
		_tgt.erase(int(nid))
	for r in ev.get("bborn", []):
		var bn: int = int(r[0])
		if _node_of.has(bn):
			continue
		var b: Building = _SL._make_building(String(r[1]))
		if b == null:
			continue
		b.faction = perm(int(r[2]))
		main.world_add(b)
		b.global_position = r[3]
		b.current_health = float(r[4])
		b.set_process(false)
		b.set_physics_process(false)
		_bind(b, bn)
	for rl in ev.get("blv", []):
		var bl2: Variant = _node_of.get(int(rl[0]))
		if bl2 != null and is_instance_valid(bl2):
			_blv_apply(bl2 as Node, int(rl[1]))
	for r in ev.get("bhp", []):
		var b2: Variant = _node_of.get(int(r[0]))
		if b2 != null and is_instance_valid(b2):
			(b2 as Building).current_health = float(r[1])
	for nid in ev.get("bgone", []):
		var b3: Variant = _node_of.get(int(nid))
		if b3 != null and is_instance_valid(b3) and (b3 as Node).is_in_group("construction_sites"):
			# Площадка достроена или снята — уходит тихо (здание придёт bborn)
			(b3 as Node).get_parent().remove_child(b3)
			(b3 as Node).queue_free()
		elif b3 != null and is_instance_valid(b3) and not (b3 as Building).is_dead():
			(b3 as Building).take_damage(1.0e12, null)
		_node_of.erase(int(nid))
	_apply_stage2(ev, main)
	_apply_stage3(ev, main)
	if _Opt.net_world:
		_apply_stage4(ev, main)
	GameManager.net_applying = false
	if ev.has("zf") and _is_num(ev["zf"]):
		var fl: Variant = _CWorldN.flood
		if fl != null and is_instance_valid(fl):
			(fl as Node).call("net_sync", int(ev["zf"]))
	var res: Variant = ev.get("res")
	if res is Dictionary:
		for t in (res as Dictionary):
			ResourceManager.set_amount(Constants.FACTION_PLAYER, int(t), float((res as Dictionary)[t]))

# ═════════════════════════════════════════════════════════════════════════════
# ПРИКАЗЫ: КЛИЕНТ → ХОСТ
func _send_order(msg: Dictionary) -> void:
	var main: Node = GameManager.main
	var sm: Variant = main.get("selection_manager") if main != null else null
	var ids := PackedInt32Array()
	if sm != null:
		for u in (sm as Node).get("selected_units"):
			if u != null and is_instance_valid(u) and u is Unit:
				var v: Variant = _nid_of.get((u as Node).get_instance_id())
				if v != null:
					ids.append(int(v))
	var out: Dictionary = msg.duplicate()
	out["u"] = ids
	# Строй клиента ([1]/[2]/[3]) едет с приказом: хост переигрывал приказ своим
	# режимом — тем, что выбран в интерфейсе хоста
	if _Opt.net_guard and sm != null:
		out["fm"] = int((sm as Node).get("formation_mode"))
		out["ff"] = int((sm as Node).get("formation_front"))
	var pk: Variant = msg.get("pick")
	if pk is Dictionary:
		var t: Variant = (pk as Dictionary).get("target")
		var tn: int = 0
		if t != null and is_instance_valid(t):
			var tv: Variant = _nid_of.get((t as Node).get_instance_id())
			tn = int(tv) if tv != null else 0
		out["pick"] = {"t": tn, "position": (pk as Dictionary).get("position", Vector3.ZERO),
			"score": float((pk as Dictionary).get("score", 0.0))}
	orders_sent += 1
	_c_order.rpc_id(1, var_to_bytes(out))

@rpc("any_peer", "reliable")
func _c_order(data: PackedByteArray) -> void:
	if role != Role.HOST:
		return
	var id: int = _sender()
	if not _clients.has(id):
		return
	var msg: Variant = bytes_to_var(data)
	if not (msg is Dictionary):
		return
	if _Opt.net_guard and (not _order_clean(msg) or GameManager.main == null or not is_instance_valid(GameManager.main)):
		guard_denied += 1
		print("[СЕТЬ] приказ клиента %d отклонён: кривой пакет или партии нет" % id)
		return
	var fac: int = int(_clients[id]["fac"])
	var units: Array = []
	for nid in (msg as Dictionary).get("u", PackedInt32Array()):
		var n: Variant = _node_of.get(int(nid))
		if n != null and is_instance_valid(n) and n is Unit and int((n as Unit).faction) == fac:
			units.append(n)
	var pk: Variant = (msg as Dictionary).get("pick")
	if pk is Dictionary:
		var tn: int = int((pk as Dictionary).get("t", 0))
		var tgt: Variant = _node_of.get(tn) if tn > 0 else null
		if tgt != null and not is_instance_valid(tgt):
			tgt = null
		(msg as Dictionary)["pick"] = {"target": tgt, "position": (pk as Dictionary).get("position", Vector3.ZERO),
			"score": float((pk as Dictionary).get("score", 0.0))}
	var sm: Variant = GameManager.main.get("selection_manager") if GameManager.main != null else null
	if sm == null:
		return
	(sm as Node).call("net_replay", fac, units, msg)
	orders_applied += 1
	print("[СЕТЬ] приказ клиента %d (сторона %d): %s, бойцов %d" % [id, fac, String((msg as Dictionary).get("op", "")), units.size()])

# ═════════════════════════════════════════════════════════════════════════════
# ЭТАП 2 (живой запуск 05.12.2026): площадки, очереди, кузница, часы — клиенту
func _apply_stage2(ev: Dictionary, main: Node) -> void:
	for r in ev.get("sborn", []):
		var sn: int = int(r[0])
		if _node_of.has(sn):
			continue
		var site: Building = load("res://scripts/ConstructionSite.gd").new()
		site.faction = perm(int(r[3]))
		site.set("target_id", String(r[1]))
		site.set("target_name", String(r[2]))
		site.set("build_time", float(r[5]))
		if r[7] != null:
			site.set("build_size", r[7])
		site.set("self_building", bool(r[9]))
		main.world_add(site)
		site.global_position = r[4]
		site.set("progress", float(r[6]))
		site.current_health = minf(float(r[8]), site.max_health)
		site.set_process(false)
		site.set_physics_process(false)
		_bind(site, sn)
	for r in ev.get("sprog", []):
		var st: Variant = _node_of.get(int(r[0]))
		if st != null and is_instance_valid(st):
			(st as Node).set("progress", float(r[1]))
			if (st as Node).has_method("_apply_progress_visual"):
				(st as Node).call("_apply_progress_visual")
			if (st as Node).has_method("_update_progress_label"):
				(st as Node).call("_update_progress_label")
	for r in ev.get("prod", []):
		var b: Variant = _node_of.get(int(r[0]))
		if b == null or not is_instance_valid(b) or not (b is Building):
			continue
		(b as Building).production_queue = (r[1] as Array).duplicate(true)
		(b as Building)._production_timer = float(r[2])
		if b is Smithy and (r as Array).size() >= 7:
			var sm := b as Smithy
			sm.research_id = String(r[3])
			sm.research_time = float(r[4])
			sm.research_timer = float(r[5])
			sm.research_queue = (r[6] as Array).duplicate(true)
	var rs: Variant = ev.get("rsch")
	if rs is Array:
		var me: int = Constants.FACTION_PLAYER
		var had: Dictionary = GameManager.researched.get(me, {})
		GameManager.net_applying = true
		for id in (rs as Array)[0]:
			if not bool(had.get(id, false)):
				GameManager.finish_research(me, String(id))
				# Исследование клиента закончил хост — оповещение здесь (upg_done_snd)
				if not had.is_empty():
					load("res://scripts/fx/UpgradeNotify.gd").done(me, "smithy")
		GameManager.net_applying = false
		var going: Dictionary = {}
		for id in (rs as Array)[1]:
			going[id] = true
		GameManager.researching[me] = going
	var clk: Variant = ev.get("clk")
	if clk is Array:
		if main.has_method("set_game_clock"):
			main.call("set_game_clock", float(clk[0]))
		GameManager.truce_override = 1 if bool(clk[1]) else 0
		GameManager.goblin_war_declared = bool(clk[2])

# ── ВЫСТРЕЛЫ И УДАРЫ: хост снимает (GameManager.net_tap), клиенту — картинка ──
const FX_ANIMS: Array = ["attack", "attack1", "attack2", "charge", "chop", "heal", "lance", "load", "recovery", "windup", "empty"]
const FX_SHOTS_PER_PKT := 28     # 8 + 28×40 = 1128 байт
const FX_ANIMS_PER_PKT := 140    # 8 + 140×8 = 1128 байт
const FX_SHOT_CAP := 600         # за такт снимка — потолок (свалка тысяч стрелков)
const FX_ANIM_CAP := 2400

func note_shot(start: Vector3, end_pos: Vector3, dist: float, speed: float, arc: float, fac: int, bone: bool, snipe: bool, fire: bool = false) -> void:
	if _clients.is_empty() or _fx_shots.size() >= FX_SHOT_CAP * 10:
		return
	_fx_shots.append_array([start.x, start.y, start.z, end_pos.x, end_pos.y, end_pos.z, dist, speed, arc,
		float(fac | (256 if bone else 0) | (512 if snipe else 0) | (1024 if fire else 0))])

func note_anim(u: Node, anim: String, dur_ms: int) -> void:
	if _clients.is_empty() or _fx_anims.size() >= FX_ANIM_CAP * 2:
		return
	var v: Variant = _nid_of.get(u.get_instance_id())
	if v == null:
		return
	var ai: int = FX_ANIMS.find(anim)
	if ai < 0:
		return
	var fc: Vector3 = (u as Unit)._facing
	var yaw: int = posmod(int(round(atan2(fc.x, fc.z) / TAU * 128.0)), 128)
	_fx_anims.append(int(v))
	_fx_anims.append(ai | (clampi(dur_ms / 10, 0, 65535) << 8) | (yaw << 24))

func _host_fx(id: int, team: Array, host_team: bool, lit: Dictionary) -> void:
	if _fx_shots.is_empty() and _fx_anims.is_empty():
		return
	var shots := PackedFloat32Array()
	var i: int = 0
	while i < _fx_shots.size():
		var vis: bool = false
		for k in [0, 3]:
			var x: float = _fx_shots[i + k]
			var z: float = _fx_shots[i + k + 2]
			if host_team:
				vis = vis or GameManager.fog_lit_at(x, z)
			else:
				vis = vis or lit.has(Vector2i(floori(x / VIS_CELL), floori(z / VIS_CELL)))
		var sf: int = int(_fx_shots[i + 9]) & 0xFF
		if vis or team.has(sf):
			shots.append_array(_fx_shots.slice(i, i + 10))
		i += 10
	var anims := PackedInt32Array()
	var j: int = 0
	while j < _fx_anims.size():
		var n: Variant = _node_of.get(_fx_anims[j])
		if n != null and is_instance_valid(n):
			var u := n as Unit
			var p: Vector3 = u.position
			var vis2: bool = team.has(int(u.faction))
			if not vis2:
				vis2 = GameManager.fog_lit_at(p.x, p.z) if host_team else lit.has(Vector2i(floori(p.x / VIS_CELL), floori(p.z / VIS_CELL)))
			if vis2:
				anims.append(_fx_anims[j])
				anims.append(_fx_anims[j + 1])
		j += 2
	var ns: int = shots.size() / 10
	var na: int = anims.size() / 2
	var si: int = 0
	var ai2: int = 0
	while si < ns or ai2 < na:
		var cs: int = mini(FX_SHOTS_PER_PKT, ns - si)
		var ca: int = mini(FX_ANIMS_PER_PKT, na - ai2) if cs == 0 else 0
		var pkt: PackedByteArray = var_to_bytes([shots.slice(si * 10, (si + cs) * 10), anims.slice(ai2 * 2, (ai2 + ca) * 2)])
		bytes_sent += pkt.size()
		_h_fx.rpc_id(id, pkt)
		si += cs
		ai2 += ca
	fx_shots_sent += ns
	fx_anims_sent += na

@rpc("authority", "unreliable")
func _h_fx(data: PackedByteArray) -> void:
	if not _bound:
		return
	bytes_got += data.size()
	var d: Variant = bytes_to_var(data)
	if not (d is Array) or (d as Array).size() < 2:
		return
	var main: Node = GameManager.main
	if main == null or not is_instance_valid(main):
		return
	var shots: PackedFloat32Array = d[0]
	var root: Node = main.call("world_root") if main.has_method("world_root") else main
	var i: int = 0
	while i + 9 < shots.size():
		var fl: int = int(shots[i + 9])
		GameManager.pj_fire = (fl & 1024) != 0
		GameManager.fire_projectile(root, Vector3(shots[i], shots[i + 1], shots[i + 2]),
			Vector3(shots[i + 3], shots[i + 4], shots[i + 5]), shots[i + 6], shots[i + 7], shots[i + 8],
			0.0, null, perm(fl & 0xFF), (fl & 256) != 0, (fl & 512) != 0)
		GameManager.pj_fire = false
		fx_shots_got += 1
		i += 10
	var anims: PackedInt32Array = d[1]
	var j: int = 0
	while j + 1 < anims.size():
		var n: Variant = _node_of.get(anims[j])
		if n != null and is_instance_valid(n) and n is Unit and not (n as Unit).is_dead():
			var w: int = anims[j + 1]
			var ai: int = w & 0xFF
			var yaw: float = float((w >> 24) & 0x7F) / 128.0 * TAU
			var u := n as Unit
			u._facing = Vector3(sin(yaw), 0.0, cos(yaw))
			u.mark_pose_dirty()
			if ai < FX_ANIMS.size():
				u._play_attack_anim(String(FX_ANIMS[ai]), ((w >> 8) & 0xFFFF) * 10)
			fx_anims_got += 1
		j += 2

# ── КОМАНДЫ КЛИЕНТА: найм, отмена, кузница, сбор, закладка (GameManager.net_cmd) ──
func send_cmd(op: String, args: Dictionary) -> void:
	if role != Role.CLIENT:
		return
	var out: Dictionary = {"op": op}
	for k in args:
		var v: Variant = args[k]
		if v is Node:
			out[k] = nid_of(v)
		elif k == "sid":
			out[k] = host_sid(int(v))
		elif v is Array and k == "w":
			var ids := PackedInt32Array()
			for w in (v as Array):
				var nid: int = nid_of(w)
				if nid > 0:
					ids.append(nid)
			out[k] = ids
		else:
			out[k] = v
	orders_sent += 1
	print("[СЕТЬ] команда хосту: %s" % op)
	_c_cmd.rpc_id(1, var_to_bytes(out))

@rpc("any_peer", "reliable")
func _c_cmd(data: PackedByteArray) -> void:
	if role != Role.HOST:
		return
	var id: int = _sender()   # стенд qa_net: пакет «от клиента» без сети
	if not _clients.has(id):
		return
	var m: Variant = bytes_to_var(data)
	if not (m is Dictionary):
		return
	var msg: Dictionary = m
	if _Opt.net_guard and (not _cmd_clean(msg) or GameManager.main == null or not is_instance_valid(GameManager.main)):
		guard_denied += 1
		print("[СЕТЬ] команда клиента %d отклонена: кривой пакет или партии нет" % id)
		return
	var fac: int = int(_clients[id]["fac"])
	var op: String = String(msg.get("op", ""))
	var b: Node = node_of(int(msg.get("b", 0))) if msg.has("b") else null
	if msg.has("b") and (b == null or int(b.get("faction")) != fac):
		print("[СЕТЬ] команда %s клиента %d: чужая или пропавшая постройка" % [op, id])
		return
	var ok: Variant = null
	# ── ПАКЕТ КЛИЕНТА НЕ ДОВЕРЕННЫЙ (аудит 08.12.2026, ручка net_cmd_strict) ──
	# Нет обязательного поля или постройка не того рода — отказ, а не вызов у null
	# (в .exe это вылет хоста); цену и время найма считает хост, а не клиент
	if _Opt.net_cmd_strict:
		var need: Dictionary = {"queue": ["b", "name"], "cancel": ["b", "name"], "cancel_at": ["b", "i"],
			"research": ["b", "id"], "unresearch": ["b", "id"], "rally": ["b", "pos"], "build": ["id", "pos"],
			"garrison": ["b"], "ungarrison": ["b"], "unroof": ["b"], "bld_up": ["b"],
			"trade": ["b", "from", "to", "amount"], "vet": ["sid", "i"], "abil": ["sid", "id"]}
		for nk in need.get(op, []):
			if not msg.has(nk):
				print("[СЕТЬ] команда %s клиента %d: нет поля «%s»" % [op, id, nk])
				return
		if op in ["queue", "cancel", "cancel_at", "rally"] and not (b is Building):
			print("[СЕТЬ] команда %s клиента %d: цель не постройка" % [op, id])
			return
		if op in ["rally", "build"] and not (msg["pos"] is Vector3 and (msg["pos"] as Vector3).is_finite()):
			print("[СЕТЬ] команда %s клиента %d: точка не задана" % [op, id])
			return
	match op:
		"queue":
			if _Opt.net_cmd_strict:
				ok = (b as Building).train_from_config(String(msg["name"]))
			else:
				ok = (b as Building).queue_unit(String(msg["name"]), msg.get("cost", {}), float(msg.get("time", 10.0)))
		"cancel":
			ok = (b as Building).cancel_order(String(msg["name"]))
		"cancel_at":
			ok = (b as Building).cancel_order_at(int(msg["i"]))
		"research":
			ok = b.call("research", String(msg["id"])) if b.has_method("research") else false
		"unresearch":
			ok = b.call("cancel_research", String(msg["id"])) if b.has_method("cancel_research") else false
		"rally":
			(b as Building).set_rally_point(msg["pos"])
			ok = true
		"build":
			var team: Array = []
			for nid in msg.get("w", PackedInt32Array()):
				var w: Node = node_of(int(nid))
				if w != null and w is Unit and int((w as Unit).faction) == fac:
					team.append(w)
			ok = GameManager.net_lay_build(fac, String(msg["id"]), msg["pos"], team, bool(msg.get("queue", false)),
				bool(msg.get("instant", false)), String(msg.get("kind", ""))) != null
		"garrison", "ungarrison":
			var sid: int = int(msg.get("sid", 0))
			var sq: Variant = GameManager.squads.get(sid)
			if not (sq is Dictionary) or int((sq as Dictionary).get("faction", -1)) != fac or not (b is Castle):
				print("[СЕТЬ] команда %s клиента %d: чужой или пропавший отряд %d" % [op, id, sid])
				return
			if op == "garrison":
				ok = (b as Castle).request_garrison(sid, bool(msg.get("run", true)), bool(msg.get("manual", false)))
			else:
				ok = (b as Castle).release_garrison(sid)
		"unroof":
			ok = (b as Castle).release_roof() if b is Castle else false
		"bld_up":
			# Улучшения постройки с клиента: оборона крепости/бараков, башня
			var mth: String = String(msg.get("m", ""))
			ok = b.call(mth) if b != null and mth in ["def_start", "def_cancel", "fort_start", "fort_cancel",
				"ballista_start", "ballista_upgrade_start", "ballista_cancel"] and b.has_method(mth) else false
		"trade":
			# Сделка на рынке клиента: курс и запас считает хост (этап 4)
			var amt: float = float(msg.get("amount", 0.0))
			if not _Opt.net_world or b == null or not b.has_method("trade") or not is_finite(amt) or amt <= 0.0:
				print("[СЕТЬ] команда trade клиента %d: отказ" % id)
				return
			ok = b.call("trade", fac, int(msg.get("from", -1)), int(msg.get("to", -1)), amt)
			world_cmds += 1 if ok else 0
		"vet":
			# Выбор награды отряда клиента (этап 4): отряд обязан быть его стороны
			var vsid: int = int(msg.get("sid", 0))
			var vsq: Variant = GameManager.squads.get(vsid)
			if not _Opt.net_world or not (vsq is Dictionary) or int((vsq as Dictionary).get("faction", -1)) != fac:
				print("[СЕТЬ] команда vet клиента %d: чужой или пропавший отряд %d" % [id, vsid])
				return
			ok = GameManager.apply_veteran_choice(vsid, int(msg.get("i", -1)))
			world_cmds += 1 if ok else 0
		"abil":
			# Тумблер способности отряда клиента (залп, стена и пр.): отряд — его стороны
			var asid: int = int(msg.get("sid", 0))
			var asq: Variant = GameManager.squads.get(asid)
			if not _Opt.net_guard or not (asq is Dictionary) or int((asq as Dictionary).get("faction", -1)) != fac:
				print("[СЕТЬ] команда abil клиента %d: чужой или пропавший отряд %d" % [id, asid])
				return
			ok = GameManager.squad_set_ability(asid, String(msg.get("id", "")), bool(msg.get("on", true)))
		_:
			print("[СЕТЬ] неизвестная команда %s" % op)
			return
	cmds_applied += 1
	print("[СЕТЬ] команда клиента %d (сторона %d): %s → %s" % [id, fac, op, str(ok)])

# ═════════════════════════════════════════════════════════════════════════════
# ПИНГИ И ПЕРЕДАЧА РЕСУРСОВ (и без сети — союзнику-Компьютеру)
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if (event as InputEventKey).keycode != KEY_G:
		return
	if GameManager.main == null or not is_instance_valid(GameManager.main):
		return
	var k := event as InputEventKey
	if k.shift_pressed or k.ctrl_pressed:
		give_ally(Constants.RESOURCE_GOLD if k.shift_pressed else Constants.RESOURCE_WOOD, 100)
		return
	var sm: Variant = GameManager.main.get("selection_manager")
	if sm == null:
		return
	var vp := get_viewport()
	var hit: Dictionary = (sm as Node).call("_screen_ray_hit", vp.get_mouse_position(), Constants.LAYER_GROUND)
	if hit.has("position"):
		ping(hit["position"])

## Пинг в точку: метка у себя и у союзников по сети
func ping(pos: Vector3) -> void:
	pos.y = 0.0
	_show_ping(pos, Constants.FACTION_PLAYER)
	if role == Role.HOST:
		_any_ping.rpc(pos, 0)
	elif role == Role.CLIENT:
		_any_ping.rpc_id(1, pos, my_fac)

@rpc("any_peer", "reliable")
func _any_ping(pos: Vector3, fac_host: int) -> void:
	if _Opt.net_guard:
		if not _is_point(pos):
			guard_denied += 1
			return
		var sid0: int = _sender()
		if role == Role.HOST:
			# Сторона — та, что хост выдал этому клиенту, а не та, что он назвал;
			# не чаще PING_PER_SEC в секунду (метка — узел и звук у всех)
			var pc: Variant = _clients.get(sid0)
			if not (pc is Dictionary):
				guard_denied += 1
				return
			var now: int = int(Time.get_ticks_usec() / 1000)  # стена: предел частоты сети, не игровой срок
			if now - int((pc as Dictionary).get("ping_t0", -100000)) >= 1000:
				(pc as Dictionary)["ping_t0"] = now
				(pc as Dictionary)["ping_n"] = 0
			(pc as Dictionary)["ping_n"] = int((pc as Dictionary).get("ping_n", 0)) + 1
			if int((pc as Dictionary)["ping_n"]) > PING_PER_SEC:
				guard_denied += 1
				return
			fac_host = int((pc as Dictionary)["fac"])
		elif sid0 != 1:
			# клиент слушает пинги только от хоста (ENet умеет ретранслировать пиров)
			guard_denied += 1
			return
	if role == Role.HOST:
		# от клиента: показать, если союзник, и разослать остальным
		var id: int = _sender()
		if Constants.allied(Constants.FACTION_PLAYER, fac_host):
			_show_ping(pos, fac_host)
		for other in _clients:
			if int(other) != id and int(other) != _fake_sender:
				_any_ping.rpc_id(int(other), pos, fac_host)
	else:
		var lf: int = perm(fac_host)
		if lf == Constants.FACTION_PLAYER or Constants.allied(Constants.FACTION_PLAYER, lf):
			_show_ping(pos, lf)

func _show_ping(pos: Vector3, f: int) -> void:
	pings_seen += 1
	last_ping = pos
	print("[СЕТЬ] пинг стороны %d в %s" % [f, str(Vector2(pos.x, pos.z).round())])
	var main: Node = GameManager.main
	if main == null or not main.has_method("world_root"):
		return
	var l := Label3D.new()
	l.text = "!"
	l.font_size = 160
	l.outline_size = 24
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.modulate = Color(1.0, 0.9, 0.2) if f == Constants.FACTION_PLAYER else Color(0.4, 0.9, 1.0)
	(main.call("world_root") as Node).add_child(l)
	l.global_position = Vector3(pos.x, GameManager.get_terrain_height(pos.x, pos.z) + 3.0, pos.z)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y + 2.0, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(l, "position:y", l.position.y, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(2.8)
	tw.tween_callback(l.queue_free)
	AudioManager.play_ui("order_move")

const PING_PER_SEC := 4

## Союзник-получатель: первая людская сторона команды (у клиента — номера свои)
func ally_side() -> int:
	for f in Constants.human_sides():
		if int(f) != Constants.FACTION_PLAYER and Constants.allied(Constants.FACTION_PLAYER, int(f)):
			return int(f)
	return -1

func give_ally(res: int, amount: int) -> int:
	var to: int = ally_side()
	if to < 0:
		print("[СОЮЗ] передать некому: союзника по команде нет")
		return 0
	if role == Role.CLIENT:
		_c_give.rpc_id(1, perm(to), res, amount)
		return amount
	return GameManager.transfer_resources(Constants.FACTION_PLAYER, to, res, amount)

@rpc("any_peer", "reliable")
func _c_give(to_host: int, res: int, amount: int) -> void:
	if role != Role.HOST:
		return
	var id: int = _sender()
	if _Opt.net_guard and (not [Constants.RESOURCE_WOOD, Constants.RESOURCE_GOLD, Constants.RESOURCE_STONE,
			Constants.RESOURCE_FOOD].has(res) or amount <= 0 or amount > 1000000):
		guard_denied += 1
		return
	if _clients.has(id):
		GameManager.transfer_resources(int(_clients[id]["fac"]), to_host, res, amount)

# ═════════════════════════════════════════════════════════════════════════════
# ОТЧЁТ КЛИЕНТА ХОСТУ (стенды: qa_net — клиентский зонд шлёт сводку раз в секунду)
var last_report: Dictionary = {}
var reports_got: int = 0

func send_report(d: Dictionary) -> void:
	if role == Role.CLIENT:
		_c_report.rpc_id(1, var_to_bytes(d))

@rpc("any_peer", "reliable")
func _c_report(data: PackedByteArray) -> void:
	if _Opt.net_guard and (role != Role.HOST or not _clients.has(_sender())):
		return
	var d: Variant = bytes_to_var(data)
	if d is Dictionary:
		last_report = d
		reports_got += 1

## Сетевой номер узла (стенды)
func nid_of(n: Node) -> int:
	if n == null or not is_instance_valid(n):
		return 0
	var v: Variant = _nid_of.get(n.get_instance_id())
	return int(v) if v != null else 0

func node_of(nid: int) -> Node:
	var v: Variant = _node_of.get(nid)
	return v if v != null and is_instance_valid(v) else null

# ═════════════════════════════════════════════════════════════════════════════
# ЭТАП 3 (ТЗ 05.12.2026, вечер): гарнизон, болты баллист, исход партии
## Отряд клиента → отряд хоста (обратный _sid_map); 0 — неизвестен
func host_sid(local_sid: int) -> int:
	for hs in _sid_map:
		if int(_sid_map[hs]) == local_sid:
			return int(hs)
	return 0

## Хост: состав гарнизонов построек стороны клиента — только изменившееся
func _host_garrison(c: Dictionary, ev: Dictionary) -> void:
	var fac: int = int(c["fac"])
	if not c.has("gq"):
		c["gq"] = {}
	var gq: Dictionary = c["gq"]
	var out: Array = []
	for b in get_tree().get_nodes_in_group(Constants.building_group(fac)):
		if not is_instance_valid(b) or not (b is Castle):
			continue
		var nv: Variant = _nid_of.get(b.get_instance_id())
		if nv == null:
			continue
		var cs := b as Castle
		var recs: Array = []
		for rec in cs.garrison:
			recs.append((rec as Dictionary).duplicate())
		var row: Array = [int(nv), recs, cs._incoming.duplicate(), cs._incoming_roof.duplicate()]
		var h: int = hash(row)
		if int(gq.get(int(nv), 0)) == h:
			continue
		gq[int(nv)] = h
		out.append(row)
	if not out.is_empty():
		ev["gar"] = out

## Клиент: укрылся/вышел по признаку снимка — та же картинка, что у хоста
## (Castle.absorb_unit / release_unit), без приказов и тика
func _client_garrison_flip(u: Unit, on: bool) -> void:
	gar_flips += 1
	u.garrisoned = on
	if on:
		u.visible = false
		u.leave_render()
		GameManager.forget_on_map(u)
		for g in Constants.UNIT_GROUPS.values():
			u.remove_from_group(String(g))
	else:
		u.visible = true
		u.add_to_group(Constants.unit_group(int(u.faction)))
		u.enter_render()
		u.sync_row()

func _apply_stage3(ev: Dictionary, main: Node) -> void:
	for r in ev.get("gar", []):
		var b: Variant = _node_of.get(int(r[0]))
		if b == null or not is_instance_valid(b) or not (b is Castle):
			continue
		var cs := b as Castle
		var recs: Array = []
		for rec in r[1]:
			var d: Dictionary = (rec as Dictionary).duplicate()
			var ls: Variant = _sid_map.get(int(d.get("sid", 0)))
			if ls == null:
				continue
			d["sid"] = int(ls)
			recs.append(d)
		cs.garrison = recs
		var inc: Array = []
		for hs in r[2]:
			var l2: Variant = _sid_map.get(int(hs))
			if l2 != null:
				inc.append(int(l2))
		cs._incoming = inc
		var ir: Dictionary = {}
		for hs in (r[3] as Dictionary):
			var l3: Variant = _sid_map.get(int(hs))
			if l3 != null:
				ir[int(l3)] = (r[3] as Dictionary)[hs]
		cs._incoming_roof = ir
		if cs.get("_roof") != null:
			cs._roof.sync()
		gar_applied += 1
	var e: Variant = ev.get("end")
	if e != null and int(e) != end_got:
		end_got = int(e)
		if main.has_method("net_outcome"):
			main.call("net_outcome", end_got)
		print("[СЕТЬ] исход партии от хоста: %s" % ["идёт", "ПОБЕДА", "ПОРАЖЕНИЕ"][clampi(end_got, 0, 2)])

## Хост: исход для команды клиента. 0 — идёт, 1 — победа, 2 — поражение.
## Команды (лобби): по выбывшим сторонам Main.sides_out, как _check_victory_teams;
## без врагов-сторон (кооп против орды) — победа хоста
func _outcome_for(fac: int) -> int:
	var m: Node = GameManager.main
	if m == null or not is_instance_valid(m) or not m.has_method("teams_rules"):
		return 0
	if not bool(m.call("teams_rules")):
		if Constants.allied(Constants.FACTION_PLAYER, fac):
			return 1 if bool(m.get("_victory_won")) else 0
		return 0
	var out: Dictionary = m.get("sides_out")
	var mine_left: int = 0
	var foes_total: int = 0
	var foes_left: int = 0
	for f in m.call("match_sides"):
		var ours: bool = int(f) == fac or Constants.allied(fac, int(f))
		if ours:
			if not out.has(f):
				mine_left += 1
		else:
			foes_total += 1
			if not out.has(f):
				foes_left += 1
	if mine_left == 0:
		return 2
	if foes_total > 0:
		return 1 if foes_left == 0 else 0
	return 1 if bool(m.get("_victory_won")) else 0

## Хост: болт баллисты (Ballista.fire_at) — клиентам картинкой
const FX_BOLT_CAP := 120
func note_bolt(from: Vector3, to: Vector3, dir: Vector3, dur: float, fac: int) -> void:
	if _fx_bolts.size() >= FX_BOLT_CAP * 10:
		return
	_fx_bolts.append_array(PackedFloat32Array([from.x, from.y, from.z, to.x, to.y, to.z, dir.x, dir.z, dur, float(fac)]))

func _host_bolts(id: int, team: Array, host_team: bool, lit: Dictionary) -> void:
	var out := PackedFloat32Array()
	var i: int = 0
	while i + 9 < _fx_bolts.size():
		var vis: bool = team.has(int(_fx_bolts[i + 9]))
		for k in [0, 3]:
			if vis:
				break
			var x: float = _fx_bolts[i + k]
			var z: float = _fx_bolts[i + k + 2]
			vis = GameManager.fog_lit_at(x, z) if host_team else lit.has(Vector2i(floori(x / VIS_CELL), floori(z / VIS_CELL)))
		if vis:
			out.append_array(_fx_bolts.slice(i, i + 10))
		i += 10
	if out.is_empty():
		return
	var pkt: PackedByteArray = var_to_bytes(out)
	bytes_sent += pkt.size()
	bolts_sent += out.size() / 10
	_h_bolts.rpc_id(id, pkt)

@rpc("authority", "unreliable")
func _h_bolts(data: PackedByteArray) -> void:
	if not _bound:
		return
	bytes_got += data.size()
	var v: Variant = bytes_to_var(data)
	if not (v is PackedFloat32Array):
		return
	var main: Node = GameManager.main
	if main == null or not is_instance_valid(main):
		return
	if _bolt_helper == null:
		# Хозяин полёта — пустой узел со «стороной» и ступенью: Ballista читает
		# host.faction (line_victims) и ballista_level (TowerTech.bolt_level) при
		# посадке; посадка у клиента сухая — урона нет, только звук и пыль
		var gs := GDScript.new()
		gs.source_code = "extends Node3D\nvar faction: int = -99\nvar ballista_level: int = 0\n"
		gs.reload()
		var hn: Node3D = gs.new()
		hn.name = "NetBoltHost"
		(main.call("world_root") if main.has_method("world_root") else main).add_child(hn)
		_bolt_helper = load("res://scripts/Ballista.gd").new()
		_bolt_helper.setup(hn)
	var a: PackedFloat32Array = v
	var i: int = 0
	while i + 9 < a.size():
		_bolt_helper._spawn_bolt(Vector3(a[i], a[i + 1], a[i + 2]), Vector3(a[i + 3], a[i + 4], a[i + 5]),
			Vector3(a[i + 6], 0.0, a[i + 7]), a[i + 8], true)
		bolts_got += 1
		i += 10

func _process_bolts(delta: float) -> void:
	if _bolt_helper != null and _bolt_helper.bolts_in_flight() > 0:
		if is_instance_valid(_bolt_helper.host):
			_bolt_helper._tick_bolts(delta)
		else:
			_bolt_helper = null

# ═════════════════════════════════════════════════════════════════════════════
# ЖИВОЙ ТЕСТ ДВУХ ПК (ручки net_live, net_stats_sec)
var _closing: bool = false
var _addr_shown: bool = false
var _stats_acc: float = 0.0
var _stats_b0: Vector2i = Vector2i.ZERO   # bytes_sent, bytes_got на прошлом замере
var _stats_s0: Vector2i = Vector2i.ZERO   # snaps_sent, snaps_got
var last_rtt_ms: int = -1
var last_loss_pct: float = -1.0
var stats_lines: int = 0

## Пинг и потери ENet по пиру: [RTT мс, потери %]
func _peer_stats(id: int) -> Vector2:
	if peer == null:
		return Vector2(-1, -1)
	var pp: ENetPacketPeer = peer.get_peer(id)
	if pp == null:
		return Vector2(-1, -1)
	return Vector2(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME),
		pp.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / float(ENetPacketPeer.PACKET_LOSS_SCALE) * 100.0)

func _stats_tick(delta: float) -> void:
	_stats_acc += delta
	if _stats_acc < _Opt.net_stats_sec:
		return
	var dt: float = _stats_acc
	_stats_acc = 0.0
	var kb_out: float = float(bytes_sent - _stats_b0.x) / 1024.0 / dt
	var kb_in: float = float(bytes_got - _stats_b0.y) / 1024.0 / dt
	var sn_out: float = float(snaps_sent - _stats_s0.x) / dt
	var sn_in: float = float(snaps_got - _stats_s0.y) / dt
	_stats_b0 = Vector2i(bytes_sent, bytes_got)
	_stats_s0 = Vector2i(snaps_sent, snaps_got)
	var parts: Array = []
	if role == Role.HOST:
		for id in _clients:
			var st: Vector2 = _peer_stats(int(id))
			last_rtt_ms = int(st.x)
			last_loss_pct = st.y
			parts.append("клиент %d (сторона %d): пинг %d мс, потери %.1f %%" % [int(id), int(_clients[id]["fac"]), int(st.x), st.y])
		if parts.is_empty():
			return
		parts.append("к клиентам %.1f КБ/с, снимков %.1f/с, болтов %d, команд %d" % [kb_out, sn_out, bolts_sent, cmds_applied])
	else:
		var st2: Vector2 = _peer_stats(1)
		last_rtt_ms = int(st2.x)
		last_loss_pct = st2.y
		parts.append("хост: пинг %d мс, потери %.1f %%, от хоста %.1f КБ/с, снимков %.1f/с, исход %d" % [int(st2.x), st2.y, kb_in, sn_in, end_got])
	stats_lines += 1
	print("[СЕТЬ] связь t=%.0f: %s" % [float(Unit.game_ms()) * 0.001, "; ".join(parts)])

func _notice(text: String) -> void:
	print("[СЕТЬ] ", text)
	var m: Node = GameManager.main
	if m != null and is_instance_valid(m):
		var hud: Variant = m.get("hud")
		if hud != null and is_instance_valid(hud) and (hud as Node).has_method("show_notice"):
			(hud as Node).call("show_notice", text, 6.0)

## Клиент: сообщение, пауза 4 с — и в меню с закрытием сессии
func _leave_to_menu(text: String) -> void:
	_notice(text)
	_closing = true
	get_tree().create_timer(4.0, true).timeout.connect(func():
		shutdown("")
		var m: Node = GameManager.main
		if m != null and is_instance_valid(m) and m.has_method("quit_to_menu"):
			m.call("quit_to_menu")
		else:
			get_tree().change_scene_to_file("res://scenes/MainMenu.tscn"))

@rpc("authority", "reliable")
func _h_bye(reason: String) -> void:
	if role != Role.CLIENT or _closing:
		return
	_leave_to_menu(reason if reason != "" else "Хост завершил сетевую партию — выход в меню")

## Закрыть сессию и СНЯТЬ сетевой режим целиком: иначе следующая одиночная
## партия в том же процессе шла бы марионеткой (net_puppet) или с отводом
## выстрелов (net_tap). Хост прощается с клиентами (надёжный пакет уходит до
## закрытия пира: закрытие отложено на 0.3 с реального времени)
func shutdown(reason: String) -> void:
	_closing = true
	if role == Role.HOST and peer != null:
		for id in _clients:
			_h_bye.rpc_id(int(id), reason)
		var pr: ENetMultiplayerPeer = peer
		# multiplayer_peer снимается ниже — опроса больше нет: прощание выталкивает
		# сам таймер (poll отправляет очередь ENet), потом пир закрывается
		pr.poll()
		get_tree().create_timer(0.3, true, false, true).timeout.connect(func():
			pr.poll()
			pr.close())
	elif peer != null:
		peer.close()
	multiplayer.multiplayer_peer = null
	role = Role.NONE
	peer = null
	_clients.clear()
	_bound = false
	_await_load = false
	GameManager.net_puppet = false
	GameManager.net_tap = false
	GameManager.net_applying = false
	GameManager.net = null
	GameManager.truce_override = -1
	if menu_net_play:
		_Opt.net_play = false
	print("[СЕТЬ] сессия закрыта")
	var par: Node = get_parent()
	if par != null:
		par.remove_child(self)
	queue_free()

## Сеть включена кнопкой меню (не ручкой) — при закрытии ручка возвращается
static var menu_net_play: bool = false
