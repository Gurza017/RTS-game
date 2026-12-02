extends Node
## СТЕНД qa_goblin_ruin — ПЕПЕЛИЩЕ ОРДЫ (01.12.2026, ручки goblin_ruin_sprite,
## goblin_ruin_big_mult). Хижина, дом вождя и кузница сносятся честным уроном:
##   A1 у каждой руины картинка Goblin_House_Destroyed
##   A2 дом вождя и кузница — пепелище крупнее хижины (по ширине квада)
##   A3 низ рисунка на земле (квад стоит от грунта, не висит и не утоплен)
## С `-- --out=<путь без .png>` в окне — снимок трёх руин сверху (глазу).
##   <godot> --headless --path . res://qa_goblin_ruin/Test.tscn -- nowait=1
const _Opt := preload("res://scripts/perf_config.gd")
const IDS := ["goblin_hut", "goblin_chief_hut", "goblin_forge"]
const SCR := {
	"goblin_hut": "res://scripts/goblin/GoblinHut.gd",
	"goblin_chief_hut": "res://scripts/goblin/GoblinChiefHut.gd",
	"goblin_forge": "res://scripts/economy/goblin_forge/GoblinForge.gd",
}
var main = null
var _fail := 0
var _pass := 0
var _out := ""

func verdict(t: String, ok: bool, d: String = "") -> void:
	if ok: _pass += 1
	else: _fail += 1
	print("  ВЕРДИКТ %s: %s%s" % [t, "ПРОШЛО" if ok else "НЕ ПРОШЛО", ("  — " + d) if d != "" else ""])

func pframes(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

func frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr(6)
	get_tree().create_timer(150.0).timeout.connect(func():
		print("  СТОРОЖ: таймаут"); get_tree().quit(1))
	call_deferred("_run")

func _run() -> void:
	if _out != "":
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
	for node in get_tree().get_nodes_in_group("all_units"):
		(node as Node).queue_free()
	await pframes(6)
	# Сухая площадка у центра
	var spot := Vector3.ZERO
	var found := false
	for r in range(0, 120, 6):
		for k in range(16):
			var ang: float = TAU * float(k) / 16.0
			var p := Vector3(cos(ang) * float(r), 0.0, sin(ang) * float(r))
			var wet := false
			for dx in [-30.0, 0.0, 30.0]:
				for dz in [-15.0, 0.0, 15.0]:
					if main.near_river(p.x + dx, p.z + dz, main.RIVER_BANK + 3.0):
						wet = true
			if not wet:
				spot = p
				found = true
				break
		if found:
			break
	for node in get_tree().get_nodes_in_group("resource_nodes"):
		if (node as Node3D).global_position.distance_to(spot) < 40.0:
			(node as Node).queue_free()
	var ruins: Dictionary = {}
	var i := 0
	for bid in IDS:
		var b: Building = load(SCR[bid]).new()
		b.faction = Constants.FACTION_GOBLIN
		main.world_add(b)
		var x: float = spot.x - 18.0 + 18.0 * float(i)
		b.global_position = Vector3(x, GameManager.get_terrain_height(x, spot.z), spot.z)
		await pframes(4)
		var at: Vector3 = b.global_position
		b.take_damage(1e12, null)
		await pframes(4)
		for r in get_tree().get_nodes_in_group("ruins"):
			if is_instance_valid(r) and String(r.get_meta("ruin_building_id", "")) == bid \
					and (r as Node3D).global_position.distance_to(at) < 1.0:
				ruins[bid] = r
		i += 1
	var paths: Array = []
	var widths: Dictionary = {}
	var ground_ok := true
	var gl: Array = []
	for bid in IDS:
		var r: Variant = ruins.get(bid)
		if r == null:
			paths.append("%s: нет руины" % bid)
			continue
		var mi := (r as Node).get_node_or_null("RuinSprite") as MeshInstance3D
		var q := mi.mesh as QuadMesh
		var tex: Texture2D = (q.material as ShaderMaterial).get_shader_parameter("tex") if q.material is ShaderMaterial else null
		var tp: String = tex.resource_path if tex != null else "?"
		if tex == null:
			for pn in ["albedo_tex", "sprite_tex", "texture_albedo", "main_tex"]:
				var t2 = (q.material as ShaderMaterial).get_shader_parameter(pn)
				if t2 is Texture2D:
					tp = (t2 as Texture2D).resource_path
		paths.append("%s: %s" % [bid, tp.get_file()])
		widths[bid] = q.size.x
		# Низ квада — у основания постройки (position.y = половина высоты)
		var bottom: float = (r as Node3D).global_position.y + mi.position.y - q.size.y * 0.5
		var gy: float = (r as Node3D).global_position.y
		gl.append("%.2f" % (bottom - gy))
		if absf(bottom - gy) > 0.05:
			ground_ok = false
	var want: String = "Goblin_House_Destroyed.png" if _Opt.goblin_ruin_sprite else "House_Destroyed.png"
	var all_ok := ruins.size() == 3
	for p in paths:
		if not String(p).ends_with(want):
			all_ok = false
	verdict("A1 руины хижины, дома вождя и кузницы — картинка %s" % want, all_ok, str(paths))
	var wh: float = float(widths.get("goblin_hut", 0.0))
	verdict("A2 дом вождя и кузница — пепелище крупнее хижины",
		wh > 0.0 and float(widths.get("goblin_chief_hut", 0.0)) > wh * 1.3 and float(widths.get("goblin_forge", 0.0)) > wh * 1.3,
		"ширина квада: хижина %.2f, вождь %.2f, кузница %.2f м" % [wh, float(widths.get("goblin_chief_hut", 0.0)), float(widths.get("goblin_forge", 0.0))])
	verdict("A3 низ рисунка на основании постройки", ground_ok, "низ − основание: %s" % str(gl))
	if _out != "":
		await frames(10)
		for h in [30.0, 55.0]:
			cam.jump_to(Vector3(spot.x, 0.0, spot.z), h)
			await frames(20)
			var path := "%s_h%d.png" % [_out, int(h)]
			get_viewport().get_texture().get_image().save_png(path)
			print("снимок: ", path)
	print("═════ ИТОГ qa_goblin_ruin: прошло %d, провалов: %d ═════" % [_pass, _fail])
	get_tree().quit()
