extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ЛЕНТЫ НОВЫХ РОДОВ ВОЙСК (ТЗ 09.11.2026): катапульта, всадник, двуручник
## ═══════════════════════════════════════════════════════════════════════════
## Пак «new units» разложен иначе, чем «{Цвет} Units»: цвет стоит и в имени
## папки, и в имени файла (Horseman_Blue/Horseman_Idle_Blue.png). Пути
## собирает game_settings (new_unit_folder / new_unit_sheet), здесь — только
## сборка AnimatedSprite3D тем же SpriteSheetParser, что у всех родов:
## кадры квадратные (сторона = высота листа), файлы адресуются ИМЕНАМИ —
## каталог не перечисляется (правило 8, экспорт).
##
## Габарит и привязка к земле — ПО САМОЙ ЛЕНТЕ, как у гоблинов и туши:
## центр = (полкадра − прозрачный низ) × размер пикселя
## (Unit._anim_bottom_px), — константа уехала бы при первой перерисовке.

const _SSParser := preload("res://scripts/SpriteSheetParser.gd")
const _GSArt := preload("res://scripts/game_settings.gd")

## Наборы лент по родам: [карта анимаций, что играет один раз]. Одним местом —
## по ним же собирается ключ кэша SpriteSheetParser, и прогрев обязан попасть
## в тот же ключ, что и рождение бойца
const SETS := {
	"swordsman": [{"idle": "Idle", "walk": "Run", "attack": "Attack"}, ["attack"]],
	"horseman": [{"idle": "Idle", "walk": "Run", "attack": "Attack", "charge": "Run"}, ["attack"]],
	"catapult": [{"idle": "IdleWithStone", "walk": "MoveWithStone", "attack": "FireStone",
		"empty": "Idle", "load": "LoadStone"}, ["attack", "load"]],
}

## ── ПРОГРЕВ ЛИСТОВ ПРИ ЗАГРУЗКЕ ПАРТИИ (ТЗ 19.11.2026, ручка art_prewarm) ──
## Листы новых родов читались в миг рождения ПЕРВОГО отряда рода: 109 мс одним
## кадром посреди боя (сторож: «отложенные вызовы 109 мс, текстуры +10.7 МБ,
## Swordsman_Attack/Run»). Здесь они собираются под экраном загрузки
static func prewarm(colors: Array) -> void:
	for uid in SETS:
		var set_u: Array = SETS[uid]
		for c in colors:
			var asp: AnimatedSprite3D = _build(String(uid), String(c), set_u[0], set_u[1])
			if asp == null and _GSArt.normalize_color(String(c)) != "Blue":
				asp = _build(String(uid), "Blue", set_u[0], set_u[1])
			if asp != null:
				asp.free()

## anims: {имя анимации в игре: имя ленты в паке}, например
## {"idle": "Idle", "walk": "Run", "attack": "Attack"}. Цвет — цвет стороны;
## нет листа такого цвета — синий (как у прочих родов: запасной набор)
static func attach(u: Unit, unit_id: String, anims: Dictionary, no_loop: Array,
		pixel: float) -> AnimatedSprite3D:
	var color: String = String(GameManager.color_of(u.faction))
	var asp: AnimatedSprite3D = _build(unit_id, color, anims, no_loop)
	if asp == null and _GSArt.normalize_color(color) != "Blue":
		asp = _build(unit_id, "Blue", anims, no_loop)
	if asp == null:
		push_warning("NewUnitArt: ленты '%s' не найдены" % unit_id)
		return null
	for child in u.get_children():
		if child is MeshInstance3D and child != u.selection_ring:
			child.visible = false
	asp.modulate = Color.WHITE
	fit_to_ground(asp, pixel)
	u.add_child(asp)
	u._active_sprite = asp
	return asp

static func _build(unit_id: String, color: String, anims: Dictionary,
		no_loop: Array) -> AnimatedSprite3D:
	var folder: String = _GSArt.new_unit_folder(unit_id, color)
	if folder.is_empty():
		return null
	var files: Dictionary = {}
	for k in anims:
		files[k] = _GSArt.new_unit_sheet(unit_id, color, String(anims[k]))
	if not _SSParser.folder_has(folder, String(files.get("idle", ""))):
		return null
	return _SSParser.build_sprite_from_map(folder, files, no_loop)

## Размер пикселя и высота центра спрайта по первому кадру покоя
static func fit_to_ground(asp: AnimatedSprite3D, pixel: float) -> void:
	asp.pixel_size = pixel
	var frames: SpriteFrames = asp.sprite_frames
	if frames == null or not frames.has_animation("idle"):
		return
	var first: Texture2D = frames.get_frame_texture("idle", 0)
	if first == null:
		return
	var at := first as AtlasTexture
	var fh: float = at.region.size.y if at != null else first.get_size().y
	if fh <= 0.0:
		return
	var pad: int = Unit._anim_bottom_px(first)
	asp.position.y = (fh * 0.5 - float(pad)) * asp.pixel_size
