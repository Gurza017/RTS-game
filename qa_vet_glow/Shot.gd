extends Node

## ОКОННЫЙ СТЕНД ЗОЛОТОГО СВЕЧЕНИЯ ВЕТЕРАНОВ (ТЗ 16.11.2026): отряд получает
## ступень — бойцы загораются золотом на VET_GLOW_SEC и плавно гаснут; знамя и
## «+XP» идут параллельно, как были. Снимки судит глаз, вердикты — буфер
## общей отрисовки (канал вспышки: 2 + сила = золото) и таймер ядра.
##   godot --audio-driver Dummy --windowed --position -5000,-5000 --path .
##     res://qa_vet_glow/Shot.tscn -- --out=<путь без .png> bg=1

const _GS := preload("res://scripts/game_settings.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

var _out := ""
var main = null
var _was: bool = false
var fails := 0

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func verdict(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		fails += 1
	print("  ВЕРДИКТ %s: %s  — %s" % [name, "ПРОШЛО" if ok else "НЕ ПРОШЛО", detail])

func _mk_squad(fac: int, at: Vector3, n: int, kind: String = "spearman") -> int:
	var sid: int = GameManager.new_squad(fac, kind)
	for i in range(n):
		var u: Unit = load("res://scenes/units/Spearman.tscn").instantiate()
		u.faction = fac
		main.world_add(u)
		var p := at + Vector3(float(i % 6) * 0.9, 0.0, float(i / 6) * 0.9)
		u.global_position = Vector3(p.x, GameManager.get_terrain_height(p.x, p.z), p.z)
		u.sync_row()
		GameManager.add_to_squad(sid, u)
	return sid

## Сила золота в буфере отрисовки у бойцов отряда: [мин, макс, число строк]
func _gold(sid: int) -> Array:
	var lo := 9.0
	var hi := -9.0
	var n := 0
	for u in (GameManager.squads[sid]["members"] as Array):
		if not is_instance_valid(u):
			continue
		var s: PackedFloat32Array = GameManager.army.rb_slot(GameManager.army.row_rb_b((u as Unit)._soa), GameManager.army.row_rb_i((u as Unit)._soa))
		if s.size() < 16:
			continue
		lo = minf(lo, s[14])
		hi = maxf(hi, s[14])
		n += 1
	return [lo, hi, n]

func _shot(tag: String) -> void:
	await get_tree().process_frame
	var path := "%s_%s.png" % [_out, tag]
	get_viewport().get_texture().get_image().save_png(path)
	print("снимок: ", path)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	if _out == "":
		_out = ProjectSettings.globalize_path("user://vet_glow")
	get_tree().create_timer(120.0).timeout.connect(func():
		print("СТОРОЖ: таймаут")
		get_tree().quit(1))
	await get_tree().process_frame
	_GS.load_view_settings()
	_was = _GS._float_markers
	_GS._float_markers = true
	DisplayServer.window_set_size(Vector2i(1600, 900))
	get_tree().root.content_scale_size = Vector2i(1600, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	await frames(12)
	if main.enemy_ai != null:
		main.enemy_ai.set_process(false)
	if main.get("goblin_ai") != null:
		main.goblin_ai.set_process(false)
	if GameManager.fog != null:
		GameManager.fog.enabled = false
		(GameManager.fog as Node3D).visible = false
	main.set_process(false)
	var cam := main.get("_camera") as RTSCamera
	cam.set_process(false)
	cam.min_height = 5.0
	cam.max_height = 200.0
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	var spot := Vector3(-40.0, 0.0, -20.0)
	cam.jump_to(spot, 34.0)
	await frames(10)
	var a_sid: int = _mk_squad(Constants.FACTION_PLAYER, spot + Vector3(-9.0, 0.0, 0.0), 30)
	var b_sid: int = _mk_squad(Constants.FACTION_PLAYER, spot + Vector3(3.0, 0.0, 0.0), 30)
	await pframes(30)
	await frames(6)
	await _shot("0_before")
	var g0: Array = _gold(a_sid)
	verdict("A0 до повышения золота нет", float(g0[1]) < 1.0 and int(g0[2]) == 30, str(g0))
	var need := 1
	while _UCfg.veteran_level_for_kills("spearman", need) < 1 and need < 5000:
		need += 1
	var lvl0: int = int(GameManager.squads[a_sid]["level"])
	var grants0: int = GameManager.vet_auto_grants
	GameManager.credit_kills(a_sid, need)
	verdict("A1 ступень выдана, знамя/маркер идут прежним путём",
		int(GameManager.squads[a_sid]["level"]) > lvl0 and GameManager.vet_auto_grants > grants0,
		"уровень %d → %d" % [lvl0, int(GameManager.squads[a_sid]["level"])])
	var glows := 0
	for u in (GameManager.squads[a_sid]["members"] as Array):
		glows += int((u as Unit).gold_glows)
	var other := 0
	for u2 in (GameManager.squads[b_sid]["members"] as Array):
		other += int((u2 as Unit).gold_glows)
	verdict("A2 загорелся весь повышенный отряд и только он", glows == 30 and other == 0, "%d / сосед %d" % [glows, other])
	# Огибающая по буферу: вход, свет 2 с, затухание
	var peak := 0.0
	var shots := {0.15: "1_rise", 1.0: "2_full", 1.9: "3_still", 2.35: "4_fade"}
	var done := {}
	var lit_at_19 := 0.0
	var end_ms := -1
	var acc := 0.0
	while true:
		await get_tree().process_frame
		# Часы — сумма дельт кадров (их и видит ядро): запись PNG съедает стену,
		# а дельта кадра после неё зажата движком
		acc += get_process_delta_time()
		var t: float = acc
		var g: Array = _gold(a_sid)
		peak = maxf(peak, float(g[1]))
		for k in shots:
			if t >= float(k) and not done.has(k):
				done[k] = true
				if is_equal_approx(float(k), 1.9):
					lit_at_19 = float(g[0])
				await _shot(String(shots[k]))
		if t > 0.5 and float(g[1]) < 1.5 and end_ms < 0:
			end_ms = int(acc * 1000.0)
		if end_ms >= 0 or t > 6.0:
			break
	await frames(4)
	await _shot("5_after")
	var hold: float = _UCfg.VET_GLOW_SEC
	var total: float = hold + _UCfg.VET_GLOW_FADE_SEC
	verdict("A3 пик золота в буфере = 2 + VET_GLOW_PEAK", absf(peak - (2.0 + _UCfg.VET_GLOW_PEAK)) < 0.03, "%.3f" % peak)
	verdict("A4 на 1.9 с отряд ещё светится в полную силу", lit_at_19 > 2.0 + _UCfg.VET_GLOW_PEAK * 0.9, "%.3f" % lit_at_19)
	verdict("A5 свечение держится %.1f с и гаснет к %.1f с" % [hold, total],
		end_ms >= int(hold * 1000.0) and end_ms <= int(total * 1000.0) + 250, "погасло на %d мс" % end_ms)
	var g9: Array = _gold(a_sid)
	verdict("A6 после затухания канал вспышки чист", float(g9[1]) < 0.01, str(g9))
	# Удар во время свечения золото не сбивает; после него вспышка удара белая, как была
	GameManager.squad_gold_glow(b_sid)
	await frames(20)
	var ub: Unit = (GameManager.squads[b_sid]["members"] as Array)[0]
	ub.take_damage(1.0, null)
	await frames(2)
	var sb: PackedFloat32Array = GameManager.army.rb_slot(GameManager.army.row_rb_b(ub._soa), GameManager.army.row_rb_i(ub._soa))
	verdict("B1 удар по светящемуся золото не сбивает", sb[14] > 2.0, "%.3f" % sb[14])
	_GS._float_markers = _was
	print("провалов: %d" % fails)
	print("=== qa_vet_glow/Shot: готово ===")
	get_tree().quit(0)
