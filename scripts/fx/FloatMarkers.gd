extends Node3D

## ═══════════════════════════════════════════════════════════════════════════
## ВСПЛЫВАЮЩИЕ МАРКЕРЫ НАД ОТРЯДАМИ И ОБЪЕКТАМИ (ТЗ 03.11.2026, третье письмо)
## ═══════════════════════════════════════════════════════════════════════════
## Значок (Sprite3D) и подпись (Label3D) медленно поднимаются на малое
## расстояние и гаснут. Источники:
##   • награда пня золотом (TrollLair) — 3 с, всегда;
##   • «+XP Level» со знаменем новой ступени — отряд поднял ранг, 1.5 с;
##   • меч — приказ атаки / Attack-Move, щит — защитная стойка и [S], 1.5 с.
## Последние три — экспериментальный режим, тумблер в настройках
## (game_settings.float_markers).
##
## ── ПУЛ, А НЕ instantiate/queue_free ───────────────────────────────────────
## Все узлы заводятся ОДИН раз (POOL_SIZE слотов при первом обращении) и
## дальше только прячутся и показываются. Когда пул занят целиком, новый
## маркер забирает слот САМОГО СТАРОГО — число узлов в дереве не растёт
## никогда, сколько бы событий ни пришло.
##
## ── ОГРАНИЧЕНИЯ В КРУПНОМ ЗАМЕСЕ ───────────────────────────────────────────
##   • маркер того же рода ближе MERGE_R, показанный меньше MERGE_SEC назад,
##     не дублируется — у прежнего перезапускается время;
##   • приказ многим отрядам сливает центры ближе MERGE_R в одну иконку и
##     показывает не больше ORDER_MAX_ICONS иконок за приказ;
##   • точка вне кадра камеры маркер не получает (слот на невидимое не тратим;
##     кроме золота пня — камера сама едет к пню);
##   • чужие отряды — только на освещённой туманом земле.
## Покадровая работа — только по живым слотам; пустой пул снимает _process.

const _GS := preload("res://scripts/game_settings.gd")
const _BannerArt := preload("res://scripts/BannerArt.gd")
const _OptFM := preload("res://scripts/perf_config.gd")

const POOL_SIZE := 40
const MERGE_R := 7.0
const MERGE_SEC := 0.6
const ORDER_MAX_ICONS := 16
## Высота значка над землёй у отряда, метры
const SQUAD_Y := 3.2
## 3 с и мельче (ТЗ 03.11.2026, пятое письмо)
const SQUAD_LIFE := 3.0
const SQUAD_RISE := 0.45
const ICON_H := 0.85
## Знамя «+XP Level» — с древком, ему нужно больше высоты, чем значку
const XP_ICON_H := 1.35
const FADE_IN := 0.12
## ТЗ 11.11.2026 (пятое письмо): значок едет за отрядом пружиной (центр
## отряда — медиана из такта коридора, она ступенчата), проявляется дольше и
## рисуется со сглаживанием (ближайший сосед «ползал» кромкой на ходу)
const FADE_IN_SMOOTH := 0.28
const FOLLOW_SEC := 0.25
## Доля жизни, с которой начинается угасание
const FADE_FROM := 0.55

const KIND_GOLD := 0
const KIND_XP := 1
const KIND_SWORD := 2
const KIND_SHIELD := 3

## ── ЗНАЧКИ ОДНОГО СТИЛЯ (ТЗ 18.11.2026, tools/make_marker_icons.py) ──
## KIND_SWORD — приказ атаки на отряд (один меч / копьё / стрела),
## KIND_AM — ход с атакой [A] (два накрест), KIND_SHIELD — «Защита» (щит,
## у стрелков — две стрелы), KIND_RAGE — рывок/ярость (огненный кулак),
## KIND_CHARGE — разгон всадников (всадник с копьём)
const KIND_AM := 4
const KIND_RAGE := 5
const KIND_CHARGE := 6
const ICON_DIR0 := "res://assets/ui/markers/"
## TZ 20.11.2026: yellow outline style (tools/make_marker_icons_outline.py)
var ICON_DIR: String = ICON_DIR0 + ("outline/" if _OptFM.marker_yellow_outline else "")
const ICON_NAMES := ["sword", "swords_cross", "spear", "spears_cross", "arrow", "arrows_cross",
	"shield", "fist", "horseman"]
const SPEAR_KINDS := {"spearman": true, "goblin_spearman": true, "horseman": true, "goblin_rider": true}
const BOW_KINDS := {"archer": true}
## Высота значка приказа и значка состояния (кулак, всадник), м
const ORDER_ICON_H := 1.0
const STATE_ICON_H := 1.3
const ORDER_LIFE := 2.4
const OUTLINE_ICON_K := 1.4
## Один значок состояния на отряд не чаще этого, мс (часы интерфейса)
const EVENT_GAP_MS := 2500
var _event_ms: Dictionary = {}

## Номер значка (ICON_NAMES) для отряда и рода события
func icon_for(sid: int, kind: int) -> int:
	if kind == KIND_RAGE:
		return 7
	if kind == KIND_CHARGE:
		return 8
	var t: String = GameManager.squad_type(sid)
	if kind == KIND_SHIELD:
		return 5 if BOW_KINDS.has(t) else 6
	# Атака пехоты и конницы — простые скрещённые мечи (marker_swords_only)
	if _OptFM.marker_swords_only and not BOW_KINDS.has(t):
		return 1
	if SPEAR_KINDS.has(t):
		return 3 if kind == KIND_AM else 2
	if BOW_KINDS.has(t):
		return 1 if kind == KIND_AM else 4
	return 1 if kind == KIND_AM else 0

## Значок состояния над отрядом: ярость/рывок, разгон конницы. Зовут бойцы —
## по одному значку на отряд за EVENT_GAP_MS
func squad_event(sid: int, kind: int) -> void:
	if not enabled() or sid <= 0:
		return
	var key: int = sid * 8 + kind
	var now: int = Time.get_ticks_msec()
	var last: Variant = _event_ms.get(key)
	if last != null and now - int(last) < EVENT_GAP_MS:
		return
	_event_ms[key] = now
	var p: Vector3 = squad_point(sid)
	if not p.is_finite():
		return
	var ic: int = icon_for(sid, kind)
	if spawn(p, _icon(ICON_DIR + ICON_NAMES[ic] + ".png"), "", Color.WHITE, ORDER_LIFE, SQUAD_RISE,
			STATE_ICON_H, 16 + ic, sid):
		AudioManager.play_ui("marker_pop")
const XP_COLOR := Color(0.35, 0.95, 0.35)

class Slot:
	var root: Node3D
	var icon: Sprite3D
	var label: Label3D
	var base: Vector3
	var t: float = 0.0
	var life: float = 1.0
	var rise: float = 0.5
	var kind: int = -1
	var born: int = 0          # порядковый номер выдачи — «самый старый»
	var active: bool = false
	## Отряд, за которым едет маркер (0 — стоит на месте). ТЗ 05.11.2026, п. 5:
	## меч/щит/знамя закреплены над ИДУЩИМ отрядом, а не отстают от него
	var sid: int = 0
	var vel: Vector3 = Vector3.ZERO
	## marker_follow_draw: anchor soldiers (raw refs) and offset from their
	## mean DRAWN point - the marker moves in the same frame as the sprites
	var anchors: Array = []
	var off: Vector3 = Vector3.ZERO

var _slots: Array = []
var _active: Array = []
var _serial: int = 0
var _tex: Dictionary = {}

## Счётчики стендам
var spawned: int = 0
var merged: int = 0
var culled: int = 0
var recycled: int = 0

func _ready() -> void:
	name = "FloatMarkers"
	_warm()
	set_process(false)

func _warm() -> void:
	if not _slots.is_empty():
		return
	for i in range(POOL_SIZE):
		var s := Slot.new()
		s.root = Node3D.new()
		s.root.name = "M%d" % i
		s.root.visible = false
		var ic := Sprite3D.new()
		ic.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		ic.no_depth_test = true
		ic.render_priority = 10
		ic.texture_filter = (BaseMaterial3D.TEXTURE_FILTER_LINEAR if _OptFM.marker_smooth
			else BaseMaterial3D.TEXTURE_FILTER_NEAREST)
		s.root.add_child(ic)
		var lb := Label3D.new()
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.no_depth_test = true
		lb.render_priority = 11
		lb.font_size = 72
		lb.outline_size = 14
		lb.pixel_size = 0.007
		s.root.add_child(lb)
		s.icon = ic
		s.label = lb
		add_child(s.root)
		_slots.append(s)

## Сколько узлов держит пул (стенду: не растёт)
func pool_nodes() -> int:
	return get_child_count()

func active_count() -> int:
	return _active.size()

static func enabled() -> bool:
	return _GS.float_markers()

# ─────────────────────────────────────────────────────────────────────────────
# ОБЩИЙ ВХОД
# ─────────────────────────────────────────────────────────────────────────────
## Показать маркер в точке мира. tex/text — любое из двух может быть пустым.
## false — слился с соседним, отсечён кадром или пул занят и отдать нечего
func spawn(pos: Vector3, tex: Texture2D, text: String, color: Color,
		life: float, rise: float, icon_h: float, kind: int, sid: int = 0) -> bool:
	_warm()
	# Золото пня — всегда: пень вне кадра сам зовёт камеру к себе (TrollLair)
	if kind != KIND_GOLD and not _in_view(pos):
		culled += 1
		return false
	# Тот же род рядом и недавно — перезапуск времени вместо второго значка
	for s in _active:
		var a := s as Slot
		if a.kind == kind and a.t < MERGE_SEC \
				and Vector2(a.base.x - pos.x, a.base.z - pos.z).length() < MERGE_R:
			a.t = 0.0
			merged += 1
			return false
	var slot: Slot = _take()
	slot.base = pos
	slot.vel = Vector3.ZERO
	slot.anchors = []
	if sid > 0 and _OptFM.marker_follow_draw:
		_pick_anchors(slot, sid)
	slot.t = 0.0
	slot.life = maxf(life, 0.1)
	slot.rise = rise
	slot.kind = kind
	slot.sid = sid
	_serial += 1
	slot.born = _serial
	tex = _trimmed(tex)
	slot.icon.texture = tex
	slot.icon.visible = tex != null
	var lab_y: float = 0.0
	if tex != null:
		# Контурный значок (ТЗ 20.11.2026) — кантик тоньше заливки, крупнее
		# на OUTLINE_ICON_K, чтобы читался в движении
		if kind >= 16 and _OptFM.marker_yellow_outline:
			icon_h *= OUTLINE_ICON_K
		slot.icon.pixel_size = icon_h / maxf(float(tex.get_height()), 1.0)
		slot.icon.position = Vector3.ZERO
		lab_y = icon_h * 0.5 + 0.45
	slot.label.text = text
	slot.label.visible = text != ""
	slot.label.modulate = color
	slot.label.position = Vector3(0.0, lab_y, 0.0)
	_apply(slot, 0.0)
	slot.root.visible = true
	if not slot.active:
		slot.active = true
		_active.append(slot)
	spawned += 1
	set_process(true)
	return true

## Иконка, обрезанная по непрозрачной области (кэш на текстуру): у слитка
## золота 24 px рисунка на холсте 128 px, и высота значка уходила в поля
var _trim: Dictionary = {}
func _trimmed(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	var key: int = tex.get_instance_id()
	var have: Variant = _trim.get(key)
	if have != null:
		return have
	var out: Texture2D = tex
	var img: Image = tex.get_image()
	if img != null:
		if img.is_compressed():
			img.decompress()
		var r: Rect2i = img.get_used_rect()
		if r.size.x > 0 and r.size.y > 0 and (r.size.x < img.get_width() or r.size.y < img.get_height()):
			var at := AtlasTexture.new()
			at.atlas = tex
			at.region = Rect2(r)
			out = at
	_trim[key] = out
	return out

func _take() -> Slot:
	for s in _slots:
		if not (s as Slot).active:
			return s
	# Пул занят: забираем самый старый живой слот
	var old: Slot = null
	for s in _active:
		var a := s as Slot
		if old == null or a.born < old.born:
			old = a
	recycled += 1
	return old

func _in_view(pos: Vector3) -> bool:
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if cam == null:
		return true
	return cam.is_position_in_frustum(pos)

## Часы подсистемы для телеметрии партии (perf_config.sys_meter, аудит 17.11.2026):
## выключено — одна проверка bool; тело такта — _process_body
const _OptSys := preload("res://scripts/perf_config.gd")
func _process(delta: float) -> void:
	if not _OptSys.sys_meter:
		_process_body(delta)
		return
	var _sys_t: int = Time.get_ticks_usec()
	_process_body(delta)
	_OptSys.sys_add("float_markers", Time.get_ticks_usec() - _sys_t)

func _process_body(delta: float) -> void:
	var i: int = _active.size() - 1
	while i >= 0:
		var s := _active[i] as Slot
		s.t += delta
		if s.t >= s.life:
			s.active = false
			s.root.visible = false
			s.icon.texture = null
			s.sid = 0
			_active.remove_at(i)
		else:
			# Маркер отряда едет за его центром; отряд пропал — остаётся там,
			# где был (знамя над павшими не прыгает в INF)
			if s.sid > 0 and _OptFM.marker_follow_draw:
				_follow_drawn(s)
			elif s.sid > 0:
				var p: Vector3 = squad_point(s.sid)
				if p.is_finite():
					if _OptFM.marker_smooth:
						var om: float = 2.0 / FOLLOW_SEC
						var x: float = om * delta
						var ex: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
						var ch: Vector3 = s.base - p
						var tmp: Vector3 = (s.vel + ch * om) * delta
						s.vel = (s.vel - tmp * om) * ex
						s.base = p + (ch + tmp) * ex
					else:
						s.base = p
			_apply(s, s.t / s.life)
		i -= 1
	if _active.is_empty():
		set_process(false)

## -- FOLLOW THE DRAWN POINT (TZ 20.11.2026, knob marker_follow_draw) --
## The squad centre (median from the corridor tick) is stepped and lags the
## sprites, and the spring chased it - "catch-up" and jerks. The marker now
## holds a fixed offset from the mean DRAWN point of a few anchor soldiers:
## the same smoothed point the core writes into the sprite buffer this frame
const ANCHOR_N := 6
func _pick_anchors(s: Slot, sid: int) -> void:
	s.anchors = []
	var raw: Variant = GameManager.squads.get(sid)
	if raw == null:
		return
	var mem: Array = (raw as Dictionary).get("members", [])
	var live: Array = []
	for m in mem:
		if m != null and is_instance_valid(m) and not (m as Unit).is_dead():
			live.append(m)
	if live.is_empty():
		return
	var step: float = maxf(1.0, float(live.size()) / float(ANCHOR_N))
	var f: float = 0.0
	while int(f) < live.size() and s.anchors.size() < ANCHOR_N:
		s.anchors.append(live[int(f)])
		f += step
	var c: Vector3 = _anchor_mean(s)
	if c.is_finite():
		s.off = Vector3(s.base.x - c.x, 0.0, s.base.z - c.z)

func _anchor_mean(s: Slot) -> Vector3:
	var acc := Vector3.ZERO
	var n := 0
	for a in s.anchors:
		if a == null or not is_instance_valid(a) or (a as Unit).is_dead():
			return Vector3.INF
		acc += (a as Unit).draw_position()
		n += 1
	if n == 0:
		return Vector3.INF
	return acc / float(n)

func _follow_drawn(s: Slot) -> void:
	var c: Vector3 = _anchor_mean(s)
	if not c.is_finite():
		# An anchor fell: new anchors, offset from the current point - no jump
		_pick_anchors(s, s.sid)
		c = _anchor_mean(s)
		if not c.is_finite():
			return
	var x: float = c.x + s.off.x
	var z: float = c.z + s.off.z
	s.base = Vector3(x, GameManager.get_terrain_height(x, z) + SQUAD_Y, z)

## Подъём — четверть синуса (быстрее в начале, мягко замирает к концу),
## прозрачность — короткое проявление и плавное угасание по smoothstep
func _apply(s: Slot, k: float) -> void:
	s.root.position = s.base + Vector3(0.0, s.rise * sin(k * PI * 0.5), 0.0)
	var a: float = 1.0
	var tin: float = s.t / (FADE_IN_SMOOTH if _OptFM.marker_smooth else FADE_IN)
	if tin < 1.0:
		a = tin * tin * (3.0 - 2.0 * tin) if _OptFM.marker_smooth else tin
	if k > FADE_FROM:
		a = minf(a, 1.0 - smoothstep(FADE_FROM, 1.0, k))
	s.icon.modulate.a = a
	s.label.modulate.a = a
	s.label.outline_modulate.a = a

# ─────────────────────────────────────────────────────────────────────────────
# ОТРЯДЫ
# ─────────────────────────────────────────────────────────────────────────────
func _icon(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex[path]

## Точка значка над отрядом; Vector3.INF — отряда нет или он не виден игроку
func squad_point(sid: int) -> Vector3:
	if sid <= 0 or not GameManager.squads.has(sid):
		return Vector3.INF
	var c: Vector2 = GameManager.squad_centre_xz(sid)
	if not c.is_finite():
		# Кэш центров ещё не заполнен (свежий отряд) — медиана состава
		var m: Vector3 = GameManager._centroid_of(GameManager.squads[sid]["members"])
		if m == Vector3.ZERO:
			return Vector3.INF
		c = Vector2(m.x, m.z)
	var fac: int = int(GameManager.squads[sid].get("faction", 0))
	if fac != Constants.FACTION_PLAYER and GameManager.fog != null \
			and bool(GameManager.fog.get("enabled")) and not GameManager.fog.is_lit(c.x, c.y):
		return Vector3.INF
	return Vector3(c.x, GameManager.get_terrain_height(c.x, c.y) + SQUAD_Y, c.y)

## Отряд поднял ранг: знамя новой ступени, «+XP», «дзынь» и клич.
## ТЗ 05.11.2026, п. 4: слова «Level» нет — уровень показывает САМО ЗНАМЯ
## (число и цвет лычек по шкале BannerArt), рядом только «+XP»
const XP_TEXT := "+XP"
func squad_level_up(sid: int, lvl: int) -> void:
	if not enabled():
		return
	var p: Vector3 = squad_point(sid)
	if not p.is_finite():
		return
	var raw: Variant = GameManager.squads.get(sid)
	if raw == null:
		return
	var sq: Dictionary = raw
	var fac: int = int(sq.get("faction", 0))
	var tex: Texture2D = null
	if fac == Constants.FACTION_GOBLIN:
		tex = _BannerArt.goblin_tongue_texture(lvl)
	else:
		tex = _BannerArt.texture_for(lvl, _BannerArt.side_of(fac))
	if spawn(p, tex, XP_TEXT, XP_COLOR, SQUAD_LIFE, SQUAD_RISE, XP_ICON_H, KIND_XP, sid):
		# Тихий звон без боевого выкрика (ТЗ 03.11.2026, пятое письмо)
		AudioManager.play_ui("marker_xp")

## Приказ отрядам: меч (атака, Attack-Move) или щит (защита, [S]). Центры
## ближе MERGE_R сливаются в одну иконку; звук — один на приказ
func squads_order(sids: Array, kind: int) -> void:
	if not enabled() or sids.is_empty():
		return
	var pts: Array = []      # [сумма XZ, число, отряд (0 — слитый), значок]
	for s in sids:
		var p: Vector3 = squad_point(int(s))
		if not p.is_finite():
			continue
		var ic: int = icon_for(int(s), kind)
		var joined := false
		for c in pts:
			if int(c[3]) != ic:
				continue
			var m: Vector3 = (c[0] as Vector3) / float(c[1])
			if Vector2(m.x - p.x, m.z - p.z).length() < MERGE_R:
				c[0] = (c[0] as Vector3) + p
				c[1] = int(c[1]) + 1
				c[2] = 0
				joined = true
				merged += 1
				break
		if not joined:
			pts.append([p, 1, int(s), ic])
	var shown := 0
	for c in pts:
		if shown >= ORDER_MAX_ICONS:
			break
		# Одиночный отряд — маркер едет за ним; слитый из нескольких — стоит
		if spawn((c[0] as Vector3) / float(c[1]), _icon(ICON_DIR + ICON_NAMES[int(c[3])] + ".png"),
				"", Color.WHITE, ORDER_LIFE, SQUAD_RISE, ORDER_ICON_H, 16 + int(c[3]), int(c[2])):
			shown += 1
	if shown > 0:
		AudioManager.play_ui("marker_pop")

static func _live_member(sid: int) -> Unit:
	for m in (GameManager.squads[sid]["members"] as Array):
		if m == null or not is_instance_valid(m):
			continue
		var u := m as Unit
		if not u.is_dead():
			return u
	return null
