extends Node
## ═══════════════════════════════════════════════════════════════════════════
## ЗНАЧОК РАБОТ НАД ПОСТРОЙКОЙ (ТЗ 07.12.2026, ручка perf_config.bld_work_icon)
## ═══════════════════════════════════════════════════════════════════════════
## Пока в постройке ИГРОКА идёт исследование или улучшение, над ней висит
## иконка этой работы в серой рамке; зелёная полоска растёт по контуру по мере
## готовности (shaders/work_badge.gdshader, доля — uniform). Работ нет — значка
## нет. Один узел на партию (Main._ready), опрос раз в SCAN_SEC: построек у
## игрока десятки, покадрового пути здесь нет.
##
## Что считается работой:
##   кузница            — текущее исследование (иконка узла древа)
##   башня              — укрепление (щит), установка/улучшение баллисты (арбалет)
##   склад / овцеферма  — улучшения хозяйства (GameManager.eco_research)
##   бараки, стрелковая, конюшня, осадная — темп найма (train_*)
##   крепость           — улучшения замка (keep_*) и ранг рыцарей (keep_vet)
## Ветки хозяйства общие на сторону: значок встаёт над постройкой, из панели
## которой заказано (GameManager.eco_site), иначе — над первой постройкой рода.
const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")
const _UpN := preload("res://scripts/fx/UpgradeNotify.gd")
const _NewIconsWB := preload("res://scripts/ui/NewIcons.gd")
const _SHADER := preload("res://shaders/work_badge.gdshader")

const SCAN_SEC := 0.2
## Сторона квада, м; подъём над точкой полоски жизни (по оси «вверх» камеры), м
const BADGE_M := 1.25
const BADGE_LIFT := 0.75
## Над башней с баллистой выше — там круг перезарядки
const BADGE_LIFT_BALLISTA := 1.65
const ICON_FORT := "icon_shield.png"
const ICON_BALLISTA := "icon_crossbow.png"
const ICON_KEEP_VET := "icon_sword.png"

var _t: float = 0.0
## instance id постройки → MeshInstance3D значка
var _badges: Dictionary = {}
var _tex: Dictionary = {}
## Стендам: работы последнего опроса — [постройка, путь иконки, доля]
var last_jobs: Array = []

func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = SCAN_SEC
	refresh()

func active_count() -> int:
	var n := 0
	for id in _badges:
		var b = _badges[id]
		if b != null and is_instance_valid(b) and (b as Node3D).visible:
			n += 1
	return n

## Значок постройки (стендам); null — нет
func badge_of(bld: Node) -> MeshInstance3D:
	if bld == null or not is_instance_valid(bld):
		return null
	var b = _badges.get(bld.get_instance_id())
	if b == null or not is_instance_valid(b) or not (b as Node3D).visible:
		return null
	return b

static func icon_path(icon: String) -> String:
	if icon == "" or icon.begins_with("res://"):
		return icon
	return _UCfg.smith_icon_path(icon)

func _texture(path: String) -> Texture2D:
	if _tex.has(path):
		return _tex[path]
	var t: Texture2D = null
	if path != "" and ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_tex[path] = t
	return t

## Работы стороны: [[постройка, путь иконки, доля 0..1], …], по одной на постройку
func jobs_of(f: int) -> Array:
	var per: Dictionary = {}      # instance id → [постройка, иконка, доля]
	var by_id: Dictionary = {}    # building_id → первая живая постройка
	for b in get_tree().get_nodes_in_group(Constants.building_group(f)):
		if not is_instance_valid(b) or not (b is Building):
			continue
		var bb := b as Building
		if bb.is_dead():
			continue
		var bid: String = String(bb.building_id)
		if bid == "":
			continue                 # стройплощадка
		if not by_id.has(bid):
			by_id[bid] = bb
		if bb is Smithy:
			var sm := bb as Smithy
			if not sm.research_id.is_empty():
				var slot: Dictionary = _UCfg.get_upgrade_slot(sm.research_id)
				_put(per, bb, icon_path(_NewIconsWB.of(slot, "icon_hammer.png")), sm.research_progress())
		elif bb.has_method("def_busy") and bid != "tower":
			if bool(bb.call("def_busy")):
				_put(per, bb, icon_path(_NewIconsWB.def_icon(ICON_FORT)), float(bb.call("def_progress")))
		elif bid == "tower" and bb.has_method("fort_busy"):
			if bool(bb.call("fort_busy")):
				_put(per, bb, icon_path(_NewIconsWB.fort_icon(ICON_FORT)), float(bb.call("fort_progress")))
			if bool(bb.call("ballista_busy")):
				_put(per, bb, icon_path(_NewIconsWB.ballista_icon(ICON_BALLISTA)), float(bb.call("ballista_progress")))
		# НАЙМ (ТЗ 18.12.2026): над бараками — пехота, над крепостью — рыцари,
		# над конюшней — конь: тот же портрет, что на кнопке найма в панели.
		# Улучшение в общей очереди ("@…") идёт своим путём ниже
		if _Opt.bld_work_icon_train and not bb.production_queue.is_empty():
			var head: Dictionary = bb.production_queue[0]
			if not head.has("upg"):
				var uid: String = String(head.get("name", ""))
				var ip: String = _NewIconsWB.unit_icon(uid)
				if ip != "":
					var tt: float = maxf(float(head.get("time", 1.0)), 0.01)
					_put(per, bb, icon_path(ip), clampf(bb._production_timer / tt, 0.0, 1.0), true)
	var eco: Variant = GameManager.eco_research.get(f)
	if eco != null:
		var sites: Variant = GameManager.eco_site.get(f)
		for key in (eco as Dictionary):
			var host: Building = null
			if sites != null:
				var iid: Variant = (sites as Dictionary).get(key)
				if iid != null:
					var o = instance_from_id(int(iid))
					if o != null and is_instance_valid(o) and o is Building and not (o as Building).is_dead():
						host = o
			if host == null:
				host = by_id.get(_UpN.eco_site_id(String(key)))
			if host == null:
				continue
			_put(per, host, icon_path(_NewIconsWB.upg_icon("eco", String(key), host)),
				GameManager.eco_progress(f, String(key)))
	if GameManager.keep_vet_researching(f):
		var castle: Building = by_id.get("castle")
		if castle != null:
			_put(per, castle, icon_path(_NewIconsWB.upg_icon("keep_vet", "", castle)), GameManager.keep_vet_progress(f))
	return per.values()

## Две работы в одной постройке — показываем ту, что ближе к концу
## Улучшение важнее найма: найм (weak) не вытесняет уже показанное улучшение,
## а улучшение вытесняет найм
static func _put(per: Dictionary, bld: Building, icon: String, frac: float, weak: bool = false) -> void:
	var id: int = bld.get_instance_id()
	var cur: Variant = per.get(id)
	if cur != null:
		var cur_weak: bool = (cur as Array).size() > 3 and bool(cur[3])
		if weak and not cur_weak:
			return
		if weak == cur_weak and float(cur[2]) >= frac:
			return
	per[id] = [bld, icon, clampf(frac, 0.0, 1.0), weak]

func refresh() -> void:
	if not _Opt.bld_work_icon:
		if not _badges.is_empty():
			_drop_all()
		last_jobs = []
		return
	var jobs: Array = jobs_of(Constants.FACTION_PLAYER)
	# Союзник в коопе (ТЗ 17.12.2026, ручка bld_work_icon_ally): его работы
	# видны так же, как свои; у врага значков нет
	if _Opt.bld_work_icon_ally and Constants.alliances_on:
		for f in Constants.battle_factions():
			if int(f) != Constants.FACTION_PLAYER and Constants.allied(Constants.FACTION_PLAYER, int(f)):
				jobs.append_array(jobs_of(int(f)))
	last_jobs = jobs
	var live: Dictionary = {}
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var up: Vector3 = cam.global_transform.basis.y.normalized() if cam != null else Vector3.UP
	for j in jobs:
		var bld: Building = j[0]
		var id: int = bld.get_instance_id()
		live[id] = true
		var node: MeshInstance3D = _badges.get(id)
		if node == null or not is_instance_valid(node):
			node = _make_badge()
			bld.add_child(node)
			_badges[id] = node
		node.visible = true
		var mat := node.material_override as ShaderMaterial
		var path: String = String(j[1])
		if String(node.get_meta("icon", "")) != path:
			node.set_meta("icon", path)
			mat.set_shader_parameter("icon_tex", _texture(path))
		mat.set_shader_parameter("progress", float(j[2]))
		var lift: float = BADGE_LIFT
		if bld.has_method("ballista_installed") and bool(bld.call("ballista_installed")):
			lift = BADGE_LIFT_BALLISTA
		node.global_position = bld.global_transform * bld.hp_bar_local_pos() + up * lift
	for id2 in _badges.keys():
		if live.has(id2):
			continue
		var n2 = _badges[id2]
		if n2 == null or not is_instance_valid(n2):
			_badges.erase(id2)
		elif (n2 as Node3D).visible:
			(n2 as Node3D).visible = false

const CORAL_BACK := Color(0.93, 0.42, 0.26, 0.96)
const CORAL_RIM := Color(0.56, 0.20, 0.06, 1.0)
const CORAL_BAR := Color(1.0, 0.90, 0.16, 1.0)

func _make_badge() -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2(BADGE_M, BADGE_M)
	var m := ShaderMaterial.new()
	m.shader = _SHADER
	m.render_priority = 12
	if _Opt.work_badge_gold:
		# Ярко-золотая полоска на тёмном канте: читается на траве и на лесе
		m.set_shader_parameter("bar_col", Color(1.0, 0.86, 0.10, 1.0))
		m.set_shader_parameter("rim_col", Color(0.16, 0.14, 0.10, 0.92))
		m.set_shader_parameter("rim_w", 0.12)
	if _Opt.upg_progress_coral:
		# Коралловая плашка в тёмно-оранжевой рамке, готовность — жёлтым
		# (ТЗ 17.12.2026): тёмный значок терялся на траве, песке и в лесу
		# Рисунок улучшения непрозрачный и закрывает подложку — цвет несёт
		# КАНТ: коралловый, под ним тёмно-оранжевая подложка (тонкая тень)
		m.set_shader_parameter("back_col", CORAL_RIM)
		m.set_shader_parameter("rim_col", CORAL_BACK)
		m.set_shader_parameter("bar_col", CORAL_BAR)
		m.set_shader_parameter("rim_w", 0.17)
	var node := MeshInstance3D.new()
	node.name = "WorkBadge"
	node.mesh = q
	node.material_override = m
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 4.0
	return node

func _drop_all() -> void:
	for id in _badges:
		var n = _badges[id]
		if n != null and is_instance_valid(n):
			(n as Node).get_parent().remove_child(n)
			(n as Node).queue_free()
	_badges.clear()
