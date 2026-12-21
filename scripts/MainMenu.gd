extends Control
class_name MainMenu

## ═══════════════════════════════════════════════════════════════════════════
## ГЛАВНОЕ МЕНЮ — ЧЕТЫРЕ КНОПКИ В РАМЕ ПОВЕРХ ИЛЛЮСТРАЦИИ (ТЗ 21.10.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Порядок страниц прежний (заказ владельца 10.09.2026):
##
##   ГЛАВНАЯ    заголовок «10 000 копейщиков» и кнопки:
##              Сражение / Мультиплеер / Загрузить / Опции / Выход
##              (06.12.2026; без ручки lobby_slots — прежние START / Загрузить /
##              Опции / Выход)
##   МУЛЬТИПЛЕЕР 4 слота и команды, размер карты, «Начать матч» (локально с
##              Компьютерами), «Создать / Подключиться» по сети
##   ЗАГРУЗИТЬ  слоты сохранений (пустой слот виден, но не нажимается)
##   ОПЦИИ      окно настроек с вкладками (scripts/ui/SettingsWindow.gd) —
##              то же окно, что открывается из паузы
##
## РЕДИЗАЙН 21.10.2026: вместо тёмно-синего фона и столбца плоских кнопок —
## процедурная иллюстрация (MenuArt), кованая рама с деревянными кнопками
## (MedievalUI), настройки — модальным окном с вкладками без прокрутки, а
## загрузка партии — полноэкранным экраном с прогрессом (LoadingScreen).
##
## ВЫБОР ЖИВЁТ НА ДИСКЕ, А НЕ В ПАМЯТИ МЕНЮ: сложность — user://difficulty.cfg,
## громкость — user://audio_settings.cfg, отображение — user://view_settings.cfg.
## Раса и цвет — в GameManager (окно настроек пишет их по выбору).

const FACTION_LABELS = ["Люди", "Нежить", "Орки", "Эльфы", "Гномы"]
const FACTION_KEYS   = ["humans", "undead", "orc", "elves", "dwarves"]

const _GS       := preload("res://scripts/game_settings.gd")
const _UIAssets := preload("res://scripts/UIAssets.gd")
const _SSParser := preload("res://scripts/SpriteSheetParser.gd")
const _Diff     := preload("res://scripts/game_difficulty_config.gd")
const _SaveLoad := preload("res://scripts/SaveLoadManager.gd")
const _MUI      := preload("res://scripts/ui/MedievalUI.gd")
const _Art      := preload("res://scripts/ui/MenuArt.gd")
const _Settings := preload("res://scripts/ui/SettingsWindow.gd")
const _Loading  := preload("res://scripts/ui/LoadingScreen.gd")
const _Lobby    := preload("res://scripts/lobby/LobbySetup.gd")
const _OptMM    := preload("res://scripts/perf_config.gd")
const _NSMM     := preload("res://scripts/net/NetSession.gd")
const _CMapMM   := preload("res://scripts/map/CustomMap.gd")

## Размер кнопок главной страницы
const BTN_W := 280
const BTN_H := 50

## Ссылки на элементы окна настроек (окно живёт всю жизнь меню, см. keep_alive)
var _player_opt: OptionButton
var _ai_opt:     OptionButton
var _player_color_opt: OptionButton
var _ai_color_opt:     OptionButton
var _diff_opt:   OptionButton
var _diff_hint:  Label = null

## Страницы: главная и загрузка — в раме меню; опции — окно поверх
var _page_main: VBoxContainer = null
var _page_load: VBoxContainer = null
var _page_opts: Control = null
## Страница лобби (ручка lobby_slots); без ручки — null
var _page_lobby: VBoxContainer = null
var _lobby_kind_opts: Array = []
var _lobby_team_opts: Array = []
var _lobby_hint: Label = null
var _menu_panel: PanelContainer = null

func _ready() -> void:
	anchor_right  = 1.0
	anchor_bottom = 1.0
	theme = _MUI.theme()
	# ВЫБОР ЧИТАЕТСЯ С ДИСКА ДО ВЁРСТКИ: списки строятся уже с прошлым выбором
	_Diff.load_saved()
	_GS.load_view_settings()
	# Игровой курсор — с первого кадра меню, а не после старта партии
	_UIAssets.install_cursor()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	AudioManager.play_menu_music()
	# Сетевой сеанс, переживший прошлую партию (пинги коопа без сети, сорванное
	# подключение), снимается: следующая партия из меню начинается начисто
	var ns: Node = _NSMM.of(get_tree())
	if ns != null:
		ns.call("shutdown", "")

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.03, 0.04)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var backdrop: TextureRect = _Art.backdrop()
	if backdrop != null:
		add_child(backdrop)
	var art = _Art.new()
	art.name = "MenuArt"
	art.overlay_only = backdrop != null
	add_child(art)

	# Заголовок — один, без подзаголовка (заказ владельца)
	var head := VBoxContainer.new()
	head.name = "MenuHead"
	head.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	head.offset_top = 36
	head.add_theme_constant_override("separation", 4)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(head)
	var title := _MUI.title_label("10 000 КОПЕЙЩИКОВ", 54)
	title.name = "MenuTitle"
	head.add_child(title)
	head.add_child(_MUI.divider(420.0))

	# Рама с кнопками — по центру, чуть ниже середины (заголовок сверху)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.offset_top = 120
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cc)
	_menu_cc = cc
	_menu_panel = PanelContainer.new()
	_menu_panel.name = "MenuPanel"
	cc.add_child(_menu_panel)
	var stack := VBoxContainer.new()
	_menu_panel.add_child(stack)

	_page_main = VBoxContainer.new()
	_page_main.name = "PageMain"
	_page_main.add_theme_constant_override("separation", 12)
	stack.add_child(_page_main)
	_build_main_page(_page_main)

	_page_load = VBoxContainer.new()
	_page_load.name = "PageLoad"
	_page_load.add_theme_constant_override("separation", 8)
	_page_load.visible = false
	stack.add_child(_page_load)
	_build_load_page(_page_load)

	if _OptMM.lobby_slots:
		_page_lobby = VBoxContainer.new()
		_page_lobby.name = "PageLobby"
		_page_lobby.add_theme_constant_override("separation", 8)
		_page_lobby.visible = false
		stack.add_child(_page_lobby)
		_build_lobby_page(_page_lobby)

	# ОКНО НАСТРОЕК строится сразу и прячется: START и стенды читают его
	# элементы, даже если игрок опции не открывал
	var win = _Settings.new()
	win.name = "PageOptions"
	win.setup(false)
	win.keep_alive = true
	add_child(win)
	win.visible = false
	win.closed.connect(func(): show_page("main"))
	_page_opts = win
	_player_opt = win.player_opt
	_ai_opt = win.ai_opt
	_player_color_opt = win.player_color_opt
	_ai_color_opt = win.ai_color_opt
	_diff_opt = win.diff_opt
	_diff_hint = win.diff_hint
	# Подменю «Сражение» зеркалит цвета и сложность окна настроек — строится после него
	if _battle_setup_on():
		_page_battle = VBoxContainer.new()
		_page_battle.name = "PageBattle"
		_page_battle.add_theme_constant_override("separation", 8)
		_page_battle.visible = false
		stack.add_child(_page_battle)
		_build_battle_page(_page_battle)
	_build_map_preview()

	var ver := Label.new()
	ver.name = "MenuFooter"
	ver.text = "Esc — назад  ·  настройки сохраняются сразу"
	ver.add_theme_font_size_override("font_size", 12)
	ver.add_theme_color_override("font_color", Color(0.85, 0.78, 0.62, 0.7))
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ver.offset_right = -16
	ver.offset_bottom = -10
	add_child(ver)
	get_viewport().size_changed.connect(_fit_menu_height)

## ── РАМА МЕНЮ ВЛЕЗАЕТ В ОКНО (ТЗ 09.12.2026, п. 1) ──────────────────────────
## Рама стоит под заголовком (отступ MENU_TOP); страница выше остатка окна —
## рама поднимается до MENU_TOP_MIN, не помещается и так — сжимается масштабом
## (низ рамки с кнопками «Назад»/«Начать» всегда внутри окна)
const MENU_TOP := 120.0
const MENU_TOP_MIN := 64.0
const MENU_BOTTOM_PAD := 28.0
var menu_fit_scale: float = 1.0
func _fit_menu_height() -> void:
	if _menu_cc == null or _menu_panel == null or not is_inside_tree():
		return
	var vh: float = get_viewport_rect().size.y
	var need: float = _menu_panel.get_combined_minimum_size().y
	var top: float = MENU_TOP
	if need > vh - top - MENU_BOTTOM_PAD:
		top = maxf(MENU_TOP_MIN, vh - need - MENU_BOTTOM_PAD)
	_menu_cc.offset_top = top
	# Нижний запас — у самого контейнера: рама центрируется в нём, и без
	# отступа низа она садилась вплотную к кромке окна (панель задач)
	_menu_cc.offset_bottom = -MENU_BOTTOM_PAD
	var room: float = vh - top - MENU_BOTTOM_PAD
	menu_fit_scale = clampf(room / maxf(need, 1.0), 0.6, 1.0)
	_menu_panel.pivot_offset = _menu_panel.size * 0.5
	_menu_panel.scale = Vector2.ONE * menu_fit_scale

## Низ рамы меню на экране (стенды): должен быть внутри окна
func menu_panel_bottom() -> float:
	if _menu_panel == null:
		return 0.0
	var r: Rect2 = _menu_panel.get_global_rect()
	var c: float = r.position.y + r.size.y * 0.5
	return c + r.size.y * 0.5 * menu_fit_scale

## Показать ровно одну страницу. Стенд зовёт её по имени
func show_page(which: String) -> void:
	if _page_main != null: _page_main.visible = (which == "main" or which == "options")
	if _page_load != null: _page_load.visible = (which == "load")
	if _page_lobby != null: _page_lobby.visible = (which == "lobby")
	if _page_battle != null: _page_battle.visible = (which == "battle")
	if _page_opts != null: _page_opts.visible = (which == "options")
	if _map_prev_panel != null:
		# панель — там, где виден список карт: «Сражение», «Мультиплеер», а без
		# подменю (battle_setup выкл) — главная
		_map_prev_panel.visible = (which == "battle" and _battle_map_opt != null) or (which == "lobby" and _lobby_cmap_opt != null) or (which == "main" and _page_battle == null and _battle_map_opt != null)
		if _menu_cc != null:
			_menu_cc.offset_right = -MAP_PREV_RESERVE if _map_prev_panel.visible else 0.0
		if _map_prev_panel.visible:
			_map_preview_refresh()
	call_deferred("_fit_menu_height")
	# под окном настроек рама меню и заголовок не нужны — окно модальное,
	# по центру, и заголовок просвечивал бы над его рамой
	if _menu_panel != null: _menu_panel.visible = (which != "options")
	var head: Node = get_node_or_null("MenuHead")
	if head != null: (head as CanvasItem).visible = (which != "options")

## Escape на странице загрузки — назад (окно настроек ловит его само)
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		if _page_lobby != null and _page_lobby.visible:
			lobby_back()
			get_viewport().set_input_as_handled()
		elif _page_battle != null and _page_battle.visible:
			show_page("main")
			get_viewport().set_input_as_handled()
		elif _page_load != null and _page_load.visible:
			show_page("main")
			get_viewport().set_input_as_handled()

# ═════════════════════════════════════════════════════════════════════════════
# ГЛАВНАЯ СТРАНИЦА
# ═════════════════════════════════════════════════════════════════════════════
func _build_main_page(vbox: VBoxContainer) -> void:
	var start := _menu_button("Сражение" if _OptMM.lobby_slots else "START", "green", 24)
	start.name = "StartButton"
	start.custom_minimum_size = Vector2(BTN_W, 62)
	start.tooltip_text = "Одиночная партия: вы против красного Компьютера и орды"
	start.pressed.connect(on_battle)
	vbox.add_child(start)

	# ── СВОИ КАРТЫ (ТЗ 08.12.2026, ручка map_editor): выбор карты партии ────
	if _OptMM.map_editor and not _battle_setup_on():
		_battle_map_opt = _custom_map_option("BattleMap")
		_battle_map_opt.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		vbox.add_child(_battle_map_opt)

	if _OptMM.lobby_slots:
		var lobby_btn := _menu_button("Мультиплеер", "steel")
		lobby_btn.tooltip_text = "Лобби матча: слоты, команды, карта, игра по сети"
		lobby_btn.name = "LobbyButton"
		lobby_btn.pressed.connect(func(): show_page("lobby"))
		vbox.add_child(lobby_btn)

	var load_btn := _menu_button("Загрузить", "steel")
	load_btn.name = "LoadButton"
	load_btn.pressed.connect(func(): show_page("load"))
	vbox.add_child(load_btn)

	if _OptMM.map_editor:
		var ed_btn := _menu_button("Редактор карт", "steel")
		ed_btn.name = "MapEditorButton"
		ed_btn.tooltip_text = "Собрать свою карту: земля, вода и броды, лес, рудники, базы сторон, лагеря орды"
		ed_btn.pressed.connect(open_map_editor)
		vbox.add_child(ed_btn)

	var opt_btn := _menu_button("Опции", "wood")
	opt_btn.name = "OptionsButton"
	opt_btn.pressed.connect(func(): show_page("options"))
	vbox.add_child(opt_btn)

	var quit_btn := _menu_button("Выход", "red")
	quit_btn.name = "QuitButton"
	quit_btn.pressed.connect(func(): get_tree().quit())
	vbox.add_child(quit_btn)

## ── СВОИ КАРТЫ В МЕНЮ ────────────────────────────────────────────────────────
## Список «Карта: случайная» + файлы user://maps. Выбор один на обе страницы
## (CustomMap.menu_pick); карту читает _on_start
var _battle_map_opt: OptionButton = null
var _lobby_cmap_opt: OptionButton = null

## ── ПРЕВЬЮ КАРТЫ (ТЗ 09.12.2026, ручка map_preview) ──────────────────────────
## Одна панель справа от рамы меню на обе страницы со списком карт: схема из
## данных карты (MapPreview), подпись и легенда. Обновляется из custom_map_pick
const _MapPrev := preload("res://scripts/map/MapPreview.gd")
var _map_prev_panel: PanelContainer = null
var _map_prev_tex: TextureRect = null
var _map_prev_cap: Label = null
## Центрирующий контейнер рамы меню: при видимом превью рама центрируется в
## остатке экрана слева от него (иначе панель превью ложится на раму)
var _menu_cc: CenterContainer = null
const MAP_PREV_RESERVE := 400.0

func _build_map_preview() -> void:
	if not (_OptMM.map_preview and _OptMM.map_editor) or (_battle_map_opt == null and _lobby_cmap_opt == null):
		return
	_map_prev_panel = PanelContainer.new()
	_map_prev_panel.name = "MapPreviewPanel"
	_map_prev_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_prev_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_map_prev_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_map_prev_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_map_prev_panel.offset_right = -18
	_map_prev_panel.offset_left = -18
	_map_prev_panel.offset_top = 40
	_map_prev_panel.offset_bottom = 40
	add_child(_map_prev_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_prev_panel.add_child(box)
	box.add_child(_MUI.hint_label("Карта", 15))
	_map_prev_tex = TextureRect.new()
	_map_prev_tex.name = "MapPreviewTex"
	_map_prev_tex.custom_minimum_size = Vector2(330, 190)
	_map_prev_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_prev_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_map_prev_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_map_prev_tex)
	_map_prev_cap = _MUI.hint_label("", 12)
	_map_prev_cap.name = "MapPreviewCaption"
	_map_prev_cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_prev_cap.custom_minimum_size = Vector2(330, 0)
	box.add_child(_map_prev_cap)
	var lg := RichTextLabel.new()
	lg.name = "MapPreviewLegend"
	lg.bbcode_enabled = true
	lg.fit_content = true
	lg.scroll_active = false
	lg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lg.custom_minimum_size = Vector2(330, 0)
	lg.add_theme_font_size_override("normal_font_size", 12)
	lg.text = "[color=#408cff]■[/color] [color=#f2403a]■[/color] [color=#fad940]■[/color] [color=#b86bf2]■[/color] старты слотов 1-4   [color=#ffd933]■[/color] золото   [color=#d1d1db]■[/color] камень" + char(10) + "[color=#ffc71a]■[/color] рудник   [color=#73d94d]■[/color] орда: лагерь, входы   [color=#8c5c33]■[/color] логово   □ шлюз" + char(10) + "[color=#27578f]■[/color] вода   [color=#78adcc]■[/color] брод   [color=#40d9d9]▨[/color] пойма (заливается)   [color=#545252]■[/color] скалы"
	box.add_child(lg)
	_map_prev_panel.visible = _page_battle == null and _battle_map_opt != null and _page_main != null and _page_main.visible
	if _menu_cc != null and _map_prev_panel.visible:
		_menu_cc.offset_right = -MAP_PREV_RESERVE
	_map_preview_refresh()

## Перерисовать превью под текущий выбор (CustomMap.menu_pick); стенд зовёт напрямую
func _map_preview_refresh() -> void:
	if _map_prev_tex == null:
		return
	var got: Array = _MapPrev.for_name(_CMapMM.menu_pick)
	_map_prev_tex.texture = got[0] as Texture2D
	if _map_prev_cap != null:
		_map_prev_cap.text = String(got[1])

func _custom_map_option(node_name: String) -> OptionButton:
	var ob := OptionButton.new()
	ob.name = node_name
	ob.focus_mode = Control.FOCUS_NONE
	ob.custom_minimum_size = Vector2(BTN_W, 32)
	ob.tooltip_text = "Карта партии: случайная (генератор) или своя из редактора карт"
	ob.add_item("Карта: случайная")
	var pick := 0
	for nm in _CMapMM.list_maps():
		ob.add_item(("Карта: %s" % _CMapMM.title_of(String(nm))) if _CMapMM.BUILTIN.has(nm) else ("Своя: %s" % String(nm)))
		ob.set_item_metadata(ob.item_count - 1, String(nm))
		if String(nm) == _CMapMM.menu_pick:
			pick = ob.item_count - 1
	if pick == 0:
		_CMapMM.menu_pick = ""
	ob.select(pick)
	ob.item_selected.connect(func(v: int): custom_map_pick(String(ob.get_item_metadata(v)) if v > 0 else ""))
	# ── СПИСОК НЕ ЗАКРЫВАЕТСЯ ПРИ ПЕРЕБОРЕ (ТЗ 15.12.2026, п. 4) ─────────────
	# Клик по карте выбирает её и обновляет превью, а список остаётся открытым:
	# карты листаются подряд. Закрывает — клик мимо списка, Escape, Enter
	# (подтверждение) и уход со страницы («Старт», «Назад» — клик мимо).
	# Наведение показывает превью наведённой карты; закрытие возвращает
	# превью выбранной
	var pp: PopupMenu = ob.get_popup()
	pp.hide_on_item_selection = false
	pp.hide_on_checkable_item_selection = false
	pp.id_focused.connect(func(idx: int): _map_preview_show(String(ob.get_item_metadata(idx)) if idx > 0 and idx < ob.item_count else ""))
	pp.popup_hide.connect(_map_preview_refresh)
	pp.window_input.connect(func(e: InputEvent):
		if e is InputEventKey and (e as InputEventKey).pressed and not (e as InputEventKey).echo \
				and ((e as InputEventKey).keycode == KEY_ENTER or (e as InputEventKey).keycode == KEY_KP_ENTER):
			pp.hide.call_deferred())
	return ob

## Превью карты по имени без выбора (наведение в открытом списке)
func _map_preview_show(nm: String) -> void:
	if _map_prev_tex == null:
		return
	var got: Array = _MapPrev.for_name(nm)
	_map_prev_tex.texture = got[0] as Texture2D
	if _map_prev_cap != null:
		_map_prev_cap.text = String(got[1])

## Выбрать свою карту по имени файла ("" — генератор); стенд зовёт напрямую
func custom_map_pick(nm: String) -> void:
	_CMapMM.menu_pick = nm
	for ob in [_battle_map_opt, _lobby_cmap_opt]:
		if ob == null:
			continue
		var sel := 0
		for i in range(1, (ob as OptionButton).item_count):
			if String((ob as OptionButton).get_item_metadata(i)) == nm:
				sel = i
		(ob as OptionButton).select(sel)
	if _lobby_map_opt != null:
		_lobby_map_opt.disabled = nm != ""
	# Кооп-карта сама включает режим «союзный Компьютер против орды»
	if _page_battle != null and nm != "" and _CMapMM.mode_of(nm) == "coop":
		battle_set_mode(1)
	_battle_refresh()
	_map_preview_refresh()

func open_map_editor() -> void:
	_net_cancel()
	get_tree().change_scene_to_file("res://scenes/MapEditor.tscn")

func _menu_button(text: String, kind: String, fs: int = 19) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(BTN_W, BTN_H)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.focus_mode = Control.FOCUS_NONE
	_MUI.style_button(b, kind, fs)
	return b

# ═════════════════════════════════════════════════════════════════════════════
# ПОДМЕНЮ «ЗАГРУЗИТЬ»
# ═════════════════════════════════════════════════════════════════════════════
## СЛОТЫ ВИДНЫ ВСЕГДА, ПУСТЫЕ — НЕ НАЖИМАЮТСЯ: пустой слот сообщает, что место
## есть, а партии в нём нет
func _build_load_page(vbox: VBoxContainer) -> void:
	vbox.add_child(_MUI.title_label("Загрузить партию", 24))
	vbox.add_child(_MUI.divider(260.0))
	var err_lbl := _MUI.hint_label("", 12)
	err_lbl.name = "LoadError"
	err_lbl.add_theme_color_override("font_color", Color(0.95, 0.62, 0.52))
	err_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	err_lbl.custom_minimum_size = Vector2(440, 0)

	# ТЗ 21.11.2026 (п. 10): автосохранение и ВСЕ ручные сохранения, свежие
	# первыми, в прокрутке — окно не растёт от их числа
	var slots: Array = [_SaveLoad.AUTOSAVE_SLOT]
	slots.append_array(_SaveLoad.list_saves())
	var scroll := ScrollContainer.new()
	scroll.name = "LoadList"
	scroll.custom_minimum_size = Vector2(456, 6 * 44)
	scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	vbox.add_child(scroll)
	for s in slots:
		var slot: int = int(s)
		var has: bool = _SaveLoad.has_save(slot)
		var btn := Button.new()
		btn.name = "Slot%d" % slot
		btn.text = _SaveLoad.slot_label(slot)
		btn.custom_minimum_size = Vector2(440, 40)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		btn.focus_mode = Control.FOCUS_NONE
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.disabled = not has
		_MUI.style_button(btn, "steel", 14)
		rows.add_child(btn)
		if not has:
			continue
		btn.pressed.connect(func():
			# Кэш листов сбрасывается ровно как при обычном старте
			_SSParser.clear_cache()
			var err: String = _SaveLoad.request_load(get_tree(), slot)
			if not err.is_empty():
				err_lbl.text = err)
	vbox.add_child(err_lbl)
	var back := _menu_button("Назад", "wood", 17)
	back.name = "BackButton"
	back.custom_minimum_size = Vector2(200, 42)
	back.pressed.connect(func(): show_page("main"))
	vbox.add_child(back)

# ═════════════════════════════════════════════════════════════════════════════
# МУЛЬТИПЛЕЕР (ручка lobby_slots): 4 слота × (Игрок/Компьютер/Пусто, К1–К4),
# размер карты, «Начать матч», сеть
# ═════════════════════════════════════════════════════════════════════════════
var _lobby_map_opt: OptionButton = null
var _lobby_start: Button = null

func _build_lobby_page(vbox: VBoxContainer) -> void:
	_Lobby.load_saved()
	vbox.add_child(_MUI.title_label("Мультиплеер", 24))
	vbox.add_child(_MUI.divider(260.0))
	_lobby_kind_opts.clear()
	_lobby_team_opts.clear()
	# ── КОМПАКТНАЯ СТРАНИЦА (ТЗ 09.12.2026, п. 1): слоты по два в строке, карта
	# одной строкой, «Начать»/«Назад» рядом — нижние кнопки не уходят под край
	# окна и панель задач (страница была выше 720 px виртуального экрана)
	var grid := GridContainer.new()
	grid.name = "LobbySlots"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(grid)
	for i in _Lobby.SLOT_COUNT:
		var row := HBoxContainer.new()
		row.name = "LobbySlot%d" % (i + 1)
		row.add_theme_constant_override("separation", 6)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var lbl := _MUI.hint_label("Слот %d" % (i + 1), 15)
		lbl.custom_minimum_size = Vector2(56, 0)
		row.add_child(lbl)
		var ko := OptionButton.new()
		ko.name = "Kind"
		ko.focus_mode = Control.FOCUS_NONE
		ko.custom_minimum_size = Vector2(128, 32)
		for t in _Lobby.KIND_LABELS:
			ko.add_item(String(t))
		ko.select(_Lobby.kind(i))
		row.add_child(ko)
		var to := OptionButton.new()
		to.name = "Team"
		to.focus_mode = Control.FOCUS_NONE
		to.custom_minimum_size = Vector2(118, 32)
		for t in _Lobby.TEAM_COUNT:
			to.add_item("Команда %d" % (t + 1))
		to.select(_Lobby.team(i) - 1)
		row.add_child(to)
		var idx: int = i
		ko.item_selected.connect(func(v: int): lobby_set(idx, v, -1))
		to.item_selected.connect(func(v: int): lobby_set(idx, -1, v + 1))
		_lobby_kind_opts.append(ko)
		_lobby_team_opts.append(to)
		grid.add_child(row)
	# Размер карты
	var mrow := HBoxContainer.new()
	mrow.name = "LobbyMap"
	mrow.add_theme_constant_override("separation", 10)
	mrow.alignment = BoxContainer.ALIGNMENT_CENTER
	var mlbl := _MUI.hint_label("Карта", 15)
	mlbl.custom_minimum_size = Vector2(70, 0)
	mrow.add_child(mlbl)
	_lobby_map_opt = OptionButton.new()
	_lobby_map_opt.name = "MapSize"
	_lobby_map_opt.focus_mode = Control.FOCUS_NONE
	_lobby_map_opt.custom_minimum_size = Vector2(170, 32)
	_lobby_map_opt.add_item("Обычная")
	_lobby_map_opt.add_item("Большая ×%s" % String.num(_OptMM.lobby_map_scale, 2))
	mrow.add_child(_lobby_map_opt)
	_lobby_map_opt.item_selected.connect(func(v: int): lobby_set_map(v))
	vbox.add_child(mrow)
	if _OptMM.map_editor:
		_lobby_cmap_opt = _custom_map_option("LobbyCustomMap")
		_lobby_cmap_opt.custom_minimum_size = Vector2(340, 32)
		mrow.add_child(_lobby_cmap_opt)
		_lobby_map_opt.disabled = _CMapMM.menu_pick != ""
	# Орда и сложность её волн (ТЗ 09.12.2026, п. 10)
	var hrow := HBoxContainer.new()
	hrow.name = "LobbyHorde"
	hrow.add_theme_constant_override("separation", 10)
	hrow.alignment = BoxContainer.ALIGNMENT_CENTER
	var hlbl := _MUI.hint_label("Орда", 15)
	hlbl.custom_minimum_size = Vector2(70, 0)
	hrow.add_child(hlbl)
	_lobby_horde_opt = OptionButton.new()
	_lobby_horde_opt.name = "LobbyHordeOn"
	_lobby_horde_opt.focus_mode = Control.FOCUS_NONE
	_lobby_horde_opt.custom_minimum_size = Vector2(200, 32)
	_lobby_horde_opt.add_item("Гоблины в партии")
	_lobby_horde_opt.add_item("Без орды")
	_lobby_horde_opt.select(0 if _Lobby.horde else 1)
	_lobby_horde_opt.item_selected.connect(func(v: int): lobby_set_horde(v == 0))
	hrow.add_child(_lobby_horde_opt)
	var wlbl := _MUI.hint_label("Волны", 15)
	hrow.add_child(wlbl)
	_lobby_waves_opt = _waves_option("LobbyWaves")
	hrow.add_child(_lobby_waves_opt)
	vbox.add_child(hrow)
	_lobby_hint = _MUI.hint_label("", 12)
	_lobby_hint.name = "LobbyHint"
	_lobby_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_hint.custom_minimum_size = Vector2(600, 0)
	vbox.add_child(_lobby_hint)
	if _OptMM.net_menu:
		_build_net_row(vbox)
	var brow := HBoxContainer.new()
	brow.name = "LobbyButtons"
	brow.add_theme_constant_override("separation", 16)
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	var back := _menu_button("Назад", "wood", 17)
	back.name = "LobbyBack"
	back.custom_minimum_size = Vector2(170, 44)
	back.pressed.connect(lobby_back)
	brow.add_child(back)
	_lobby_start = _menu_button("Начать матч", "green", 20)
	_lobby_start.name = "LobbyStart"
	_lobby_start.custom_minimum_size = Vector2(240, 46)
	_lobby_start.tooltip_text = "Партия на этом ПК: вы и Компьютеры по слотам"
	_lobby_start.pressed.connect(lobby_start_pressed)
	brow.add_child(_lobby_start)
	vbox.add_child(brow)
	_lobby_refresh()

var _lobby_horde_opt: OptionButton = null
var _lobby_waves_opt: OptionButton = null
var _battle_opp_opt: OptionButton = null
var _battle_waves_opt: OptionButton = null
## Противник «Сражения»: 0 — копейщики и орда, 1 — только копейщики, 2 — только орда
static var battle_opp: int = 0

## Список сложности волн орды; выбор пишется сразу (user://difficulty.cfg)
func _waves_option(node_name: String) -> OptionButton:
	var ob := OptionButton.new()
	ob.name = node_name
	ob.focus_mode = Control.FOCUS_NONE
	ob.custom_minimum_size = Vector2(150, 32)
	for t in _Diff.WAVES_LABELS:
		ob.add_item(String(t))
	ob.select(_Diff.horde_waves())
	ob.tooltip_text = "Сложность волн орды гоблинов"
	ob.item_selected.connect(func(v: int): set_horde_waves(v))
	return ob

## Сложность волн орды (стенд зовёт напрямую): 0 лёгкая, 1 средняя, 2 сложная
func set_horde_waves(v: int) -> void:
	_Diff.set_horde_waves(v)
	_Diff.save()
	for ob in [_lobby_waves_opt, _battle_waves_opt]:
		if ob != null and (ob as OptionButton).selected != v:
			(ob as OptionButton).select(v)
	_lobby_refresh()
	_battle_refresh()

## Орда в партии из «Мультиплеера»
func lobby_set_horde(on: bool) -> void:
	_Lobby.horde = on
	_Lobby.save()
	_lobby_refresh()

## Размер карты: 0 — обычная (×1.0), 1 — большая (lobby_map_scale)
func lobby_set_map(v: int) -> void:
	_Lobby.map_scale = 1.0 if v == 0 else _OptMM.lobby_map_scale
	_Lobby.save()
	_lobby_refresh()

## Сколько Игроков в составе (второй и следующие — места сетевых клиентов)
func _lobby_players() -> int:
	var n: int = 0
	for i in _Lobby.SLOT_COUNT:
		if _Lobby.kind(i) == _Lobby.KIND_PLAYER:
			n += 1
	return n

## «Начать матч»: партия на этом ПК по составу лобби. Второй Игрок — только по
## сети («Создать»). Стенд зовёт напрямую; false — состав не годен
func lobby_start_pressed() -> bool:
	_net_cancel()
	if _lobby_players() != 1:
		_lobby_refresh()
		return false
	_on_start()
	return true

## «Назад»/Esc: сорванное или идущее подключение снимается
func lobby_back() -> void:
	_net_cancel()
	show_page("main")

## Снять сеанс, поднятый кнопками сети, пока партия не началась
func _net_cancel() -> void:
	var ns: Node = _NSMM.of(get_tree())
	if ns != null:
		ns.call("shutdown", "")
		if _net_status != null:
			_net_status.text = "Сеть: порт %d" % _OptMM.net_port
	if _net_timer != null:
		_net_timer.queue_free()
		_net_timer = null

## ── СЕТЬ ИЗ МЕНЮ (этап 3, ручка net_menu; видна только со страницей лобби) ──
## «Создать» — хост на порту net_port и старт партии по составу лобби (второй
## Игрок слота — место клиента); «Подключиться» — к адресу из поля, сцену
## партии клиент открывает сам по слепку хоста. Строка под кнопками — статус
var _net_ip: LineEdit = null
var _net_status: Label = null
var _net_timer: Timer = null

func _build_net_row(vbox: VBoxContainer) -> void:
	vbox.add_child(_MUI.divider(260.0))
	var nh := _MUI.hint_label("По сети: «Создать» — вы хост (второй Игрок — место друга), «Подключиться» — к хосту", 12)
	nh.name = "NetHint"
	nh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nh.custom_minimum_size = Vector2(600, 0)
	vbox.add_child(nh)
	var row := HBoxContainer.new()
	row.name = "LobbyNet"
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var host_b := _menu_button("Создать", "steel", 16)
	host_b.name = "NetHost"
	host_b.custom_minimum_size = Vector2(140, 38)
	host_b.pressed.connect(net_host_pressed)
	row.add_child(host_b)
	_net_ip = LineEdit.new()
	_net_ip.name = "NetIp"
	_net_ip.text = "127.0.0.1"
	_net_ip.custom_minimum_size = Vector2(160, 34)
	_net_ip.placeholder_text = "адрес хоста"
	row.add_child(_net_ip)
	var join_b := _menu_button("Подключиться", "steel", 16)
	join_b.name = "NetJoin"
	join_b.custom_minimum_size = Vector2(170, 38)
	join_b.pressed.connect(net_join_pressed)
	row.add_child(join_b)
	vbox.add_child(row)
	_net_status = _MUI.hint_label("Сеть: порт %d" % _OptMM.net_port, 12)
	_net_status.name = "NetStatus"
	_net_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_net_status)

func _net_session() -> Node:
	if not _OptMM.net_play:
		_NSMM.menu_net_play = true
	_OptMM.net_play = true
	var ns: Node = _NSMM.ensure(get_tree())
	GameManager.net = ns
	if _net_timer == null:
		_net_timer = Timer.new()
		_net_timer.wait_time = 0.5
		_net_timer.timeout.connect(func():
			# Сессию ищем каждый раз: закрытая (shutdown) заменяется новым узлом
			var cur: Node = _NSMM.of(get_tree())
			if _net_status != null and cur != null and is_instance_valid(cur) and not cur.is_queued_for_deletion():
				_net_status.text = "Сеть: " + String(cur.get("status")))
		add_child(_net_timer)
		_net_timer.start()
	return ns

## Стенд зовёт напрямую. false — порт занят (статус в строке)
func net_host_pressed() -> bool:
	var ns: Node = _net_session()
	if int(ns.get("role")) != 0:
		return false
	if not bool(ns.call("host", _OptMM.net_port)):
		_net_status.text = "Сеть: " + String(ns.get("status"))
		return false
	_on_start()
	return true

func net_join_pressed() -> bool:
	var ns: Node = _net_session()
	if int(ns.get("role")) != 0:
		return false
	var ip: String = _net_ip.text.strip_edges() if _net_ip != null else "127.0.0.1"
	return bool(ns.call("join", ip if ip != "" else "127.0.0.1", _OptMM.net_port))

## Смена слота (стенд зовёт напрямую): kind/team < 0 — не трогать
func lobby_set(i: int, k: int, t: int) -> void:
	if k >= 0:
		_Lobby.set_kind(i, k)
	if t > 0:
		_Lobby.set_team(i, t)
	_Lobby.save()
	_lobby_refresh()

func _lobby_refresh() -> void:
	for i in _lobby_team_opts.size():
		var to: OptionButton = _lobby_team_opts[i]
		to.disabled = _Lobby.kind(i) == _Lobby.KIND_EMPTY
	for i in _lobby_kind_opts.size():
		var ko: OptionButton = _lobby_kind_opts[i]
		if ko.selected != _Lobby.kind(i):
			ko.select(_Lobby.kind(i))
		var to2: OptionButton = _lobby_team_opts[i]
		if to2.selected != _Lobby.team(i) - 1:
			to2.select(_Lobby.team(i) - 1)
	if _lobby_map_opt != null:
		_lobby_map_opt.select(1 if _map_scale_now() > 1.01 else 0)
	var players: int = _lobby_players()
	if _lobby_start != null:
		_lobby_start.disabled = players != 1
	if _lobby_hint == null:
		return
	var txt: String = "Режим: " + _Lobby.mode_label() + " · карта ×" + String.num(_map_scale_now(), 2)
	txt += " · " + ("волны: " + _Diff.horde_waves_label() if _Lobby.horde else "без орды")
	if _lobby_horde_opt != null:
		_lobby_horde_opt.select(0 if _Lobby.horde else 1)
	if _lobby_waves_opt != null:
		_lobby_waves_opt.disabled = not _Lobby.horde
	if players == 0:
		txt += "\n⚠ нужен хотя бы один Игрок"
	elif players > 1:
		# Второй Игрок — место сетевого клиента: «Создать» ждёт его
		txt += "\nВторой Игрок — по сети: «Создать» ждёт его, «Подключиться» — войти к хосту"
	elif not _Lobby.is_classic():
		if _Lobby.allied(_Lobby.FACTION_PLAYER, _Lobby.FACTION_ENEMY):
			txt += "\nКомпьютер-союзник воюет с ордой; победа — снести постройки орды"
	_lobby_hint.text = txt

## Размер карты, с которым начнётся матч из лобби
func _map_scale_now() -> float:
	if _Lobby.map_scale > 0.0:
		return _Lobby.map_scale
	return maxf(_OptMM.coop_map_scale, _OptMM.lobby_map_scale) if not _Lobby.is_classic() else _OptMM.coop_map_scale

# ═════════════════════════════════════════════════════════════════════════════
# СТАРТ ПАРТИИ И ЭКРАН ЗАГРУЗКИ
# ═════════════════════════════════════════════════════════════════════════════
## «Сражение»: одиночная партия — классический состав в памяти (файл лобби не
## трогается), обычная карта, без сети
func on_battle() -> void:
	if _battle_setup_on():
		_net_cancel()
		_battle_refresh()
		show_page("battle")
		return
	if _OptMM.lobby_slots:
		_net_cancel()
		_Lobby.reset_defaults()
	_on_start()

# ══════════════════════════════════════════════════════════════════════════════
# ПОДМЕНЮ «СРАЖЕНИЕ» (ТЗ 08.12.2026 вечер, ручка battle_setup)
# ══════════════════════════════════════════════════════════════════════════════
## Карта, режим, цвета, сложность и «Старт» на одной странице. Состав партии —
## в памяти (файл лобби не трогается): классика или «слот 2 — Компьютер команды 1»
static var battle_coop: bool = false
var _page_battle: VBoxContainer = null
var _battle_mode_opt: OptionButton = null
var _battle_pcol: OptionButton = null
var _battle_acol: OptionButton = null
var _battle_acol_lbl: Label = null
var _battle_diff: OptionButton = null
var _battle_hint: Label = null

func _battle_setup_on() -> bool:
	return _OptMM.battle_setup and _OptMM.lobby_slots

func _battle_row(vbox: VBoxContainer, title: String, ctl: Control) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var lbl := _MUI.hint_label(title, 15)
	lbl.custom_minimum_size = Vector2(150, 0)
	row.add_child(lbl)
	ctl.custom_minimum_size = Vector2(330, 34)
	row.add_child(ctl)
	vbox.add_child(row)
	return lbl

## Список-зеркало списка окна настроек: те же пункты, выбор уходит в оригинал
## его же сигналом (запись в GameManager/файл — одна, в окне настроек)
func _battle_mirror(src: OptionButton, node_name: String) -> OptionButton:
	var ob := OptionButton.new()
	ob.name = node_name
	ob.focus_mode = Control.FOCUS_NONE
	for i in range(src.item_count):
		ob.add_item(src.get_item_text(i))
		ob.set_item_icon(i, src.get_item_icon(i))
	ob.select(maxi(src.selected, 0))
	ob.item_selected.connect(func(v: int):
		src.select(v)
		src.item_selected.emit(v)
		_battle_refresh())
	return ob

func _build_battle_page(vbox: VBoxContainer) -> void:
	vbox.add_child(_MUI.title_label("Сражение", 24))
	vbox.add_child(_MUI.divider(260.0))
	if _OptMM.map_editor:
		_battle_map_opt = _custom_map_option("BattleMap")
		_battle_row(vbox, "Карта", _battle_map_opt)
	_battle_mode_opt = OptionButton.new()
	_battle_mode_opt.name = "BattleMode"
	_battle_mode_opt.focus_mode = Control.FOCUS_NONE
	_battle_mode_opt.add_item("Против Компьютера и орды")
	_battle_mode_opt.add_item("Кооп: Компьютер-союзник против орды")
	_battle_mode_opt.tooltip_text = "Команда Компьютера: противник (команда 2) или союзник (ваша команда 1)"
	_battle_mode_opt.select(1 if battle_coop else 0)
	_battle_mode_opt.item_selected.connect(func(v: int): battle_set_mode(v))
	_battle_row(vbox, "Режим и команды", _battle_mode_opt)
	# Противник и сложность волн орды (ТЗ 09.12.2026, п. 10)
	_battle_opp_opt = OptionButton.new()
	_battle_opp_opt.name = "BattleOpponent"
	_battle_opp_opt.focus_mode = Control.FOCUS_NONE
	_battle_opp_opt.add_item("Копейщики и орда гоблинов")
	_battle_opp_opt.add_item("Только копейщики (без орды)")
	_battle_opp_opt.add_item("Только орда гоблинов")
	_battle_opp_opt.select(battle_opp)
	_battle_opp_opt.item_selected.connect(func(v: int): battle_set_opponent(v))
	_battle_row(vbox, "Противник", _battle_opp_opt)
	_battle_waves_opt = _waves_option("BattleWaves")
	_battle_row(vbox, "Волны орды", _battle_waves_opt)
	_battle_pcol = _battle_mirror(_player_color_opt, "BattlePlayerColor")
	_battle_row(vbox, "Ваш цвет", _battle_pcol)
	_battle_acol = _battle_mirror(_ai_color_opt, "BattleAiColor")
	_battle_acol_lbl = _battle_row(vbox, "Цвет противника", _battle_acol)
	_battle_diff = _battle_mirror(_diff_opt, "BattleDifficulty")
	_battle_row(vbox, "Сложность", _battle_diff)
	_battle_hint = _MUI.hint_label("", 12)
	_battle_hint.name = "BattleHint"
	_battle_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_battle_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_battle_hint.custom_minimum_size = Vector2(480, 0)
	vbox.add_child(_battle_hint)
	var brow := HBoxContainer.new()
	brow.name = "BattleButtons"
	brow.add_theme_constant_override("separation", 16)
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	var back := _menu_button("Назад", "wood", 17)
	back.name = "BattleBack"
	back.custom_minimum_size = Vector2(170, 44)
	back.pressed.connect(func(): show_page("main"))
	brow.add_child(back)
	var go := _menu_button("Старт", "green", 22)
	go.name = "BattleStart"
	go.custom_minimum_size = Vector2(240, 48)
	go.pressed.connect(battle_start_pressed)
	brow.add_child(go)
	vbox.add_child(brow)
	_battle_refresh()

## Противник «Сражения» (стенд зовёт напрямую): 0 — копейщики и орда,
## 1 — только Компьютер-копейщики (деревни орды нет), 2 — только орда (слот
## Компьютера пуст, победа — снести постройки орды). В коопе противник — орда
func battle_set_opponent(v: int) -> void:
	battle_opp = clampi(v, 0, 2)
	if _battle_opp_opt != null and _battle_opp_opt.selected != battle_opp:
		_battle_opp_opt.select(battle_opp)
	_battle_refresh()

## Режим: 0 — классика (Компьютер-противник), 1 — кооп (Компьютер-союзник)
func battle_set_mode(v: int) -> void:
	battle_coop = v == 1
	if _battle_mode_opt != null and _battle_mode_opt.selected != v:
		_battle_mode_opt.select(v)
	_battle_refresh()

func _battle_refresh() -> void:
	if _page_battle == null:
		return
	# Окно настроек могло поменять цвет/сложность — зеркала догоняют
	for pair in [[_battle_pcol, _player_color_opt], [_battle_acol, _ai_color_opt], [_battle_diff, _diff_opt]]:
		if pair[0] != null and pair[1] != null and (pair[0] as OptionButton).selected != (pair[1] as OptionButton).selected:
			(pair[0] as OptionButton).select(maxi((pair[1] as OptionButton).selected, 0))
	if _battle_acol_lbl != null:
		_battle_acol_lbl.text = "Цвет союзника" if battle_coop else "Цвет противника"
	if _battle_hint == null:
		return
	var nm: String = _CMapMM.menu_pick
	var txt: String = ""
	if _battle_opp_opt != null:
		_battle_opp_opt.disabled = battle_coop
	if _battle_waves_opt != null:
		_battle_waves_opt.disabled = not battle_coop and battle_opp == 1
	if battle_coop:
		txt = "Вы и Компьютер — одна команда. Победа — снести постройки орды."
	elif battle_opp == 1:
		txt = "Вы против Компьютера-копейщиков; орды гоблинов в партии нет."
	elif battle_opp == 2:
		txt = "Вы против орды гоблинов; Компьютера нет. Победа — снести постройки орды."
	else:
		txt = "Вы против Компьютера-копейщиков; орда враждебна всем."
	if battle_coop or battle_opp != 1:
		txt += "\nВолны орды: " + _Diff.horde_waves_label() + " — " + String(_Diff.WAVES_HINTS[_Diff.horde_waves()])
	if nm != "" and _CMapMM.mode_of(nm) == "coop" and not battle_coop:
		txt += "\n⚠ Эта карта — кооперативная: базы стоят рядом, Компьютер-противник начнёт у вашего порога."
	if _battle_pcol != null and _battle_acol != null and _battle_pcol.selected == _battle_acol.selected:
		txt += "\nЦвета совпали — Компьютеру будет выдан другой."
	if _diff_hint != null and _diff_hint.text != "":
		txt += "\n" + _diff_hint.text
	_battle_hint.text = txt

## «Старт» подменю: состав в памяти и запуск. Стенд зовёт напрямую
func battle_start_pressed() -> void:
	_net_cancel()
	_Lobby.reset_defaults()
	if battle_coop:
		_Lobby.set_team(1, 1)
	elif battle_opp == 1:
		_Lobby.horde = false
	elif battle_opp == 2:
		_Lobby.set_kind(1, _Lobby.KIND_EMPTY)
	_on_start()

func _on_start() -> void:
	# Новая партия из меню — сценарий красного тянется по зерну (RedScenario,
	# ручка red_scenario "auto"); стенды, грузящие Main.tscn напрямую, — classic
	preload("res://scripts/ai/RedScenario.gd").menu_match = true
	# Своя карта (редактор карт): читается из файла здесь; нет/битая — генератор
	# Висящее «Подключиться» (хост не ответил) снимается: иначе слепок опоздавшего
	# хоста перезапустил бы сцену посреди этой партии
	var ns0: Node = _NSMM.of(get_tree())
	if _OptMM.net_guard and ns0 != null and int(ns0.get("role")) == 2 and not bool(ns0.get("_bound")):
		ns0.call("abort_join")
	_CMapMM.test_from_editor = false
	_CMapMM.selected = {}
	if _OptMM.map_editor and _CMapMM.menu_pick != "":
		var cm: Dictionary = _CMapMM.load_file(_CMapMM.menu_pick)
		if _CMapMM.valid(cm):
			_CMapMM.selected = cm
		else:
			push_warning("Своя карта «%s» не читается — партия на карте генератора" % _CMapMM.menu_pick)
	# Окно настроек уже записало выбор в GameManager; читаем и сверяемся
	GameManager.player_faction_name = FACTION_KEYS[maxi(_player_opt.selected, 0)]
	GameManager.ai_faction_name     = FACTION_KEYS[maxi(_ai_opt.selected, 0)]
	GameManager.player_color = String(_GS.COLORS[maxi(_player_color_opt.selected, 0)])
	GameManager.ai_color     = String(_GS.COLORS[maxi(_ai_color_opt.selected, 0)])
	# Одинаковый цвет у сторон = неразличимые армии. Разводим принудительно
	if GameManager.player_color == GameManager.ai_color:
		for c in _GS.COLORS:
			if String(c) != GameManager.player_color:
				GameManager.ai_color = String(c)
				break
	# Кэш спрайт-листов держит НАБОРЫ ПО ПУТЯМ и переживает смену сцены
	_SSParser.clear_cache()
	_show_loader()
	await get_tree().process_frame
	await get_tree().process_frame
	# ── РЕСУРСЫ СЦЕНЫ — В ФОНЕ, С ЧЕСТНОЙ ДОЛЕЙ ─────────────────────────────
	# Пока поток грузит Main.tscn и его зависимости, кадры идут, и полоса с
	# иллюстрацией живые. Не вышло запросить фоновую загрузку — обычная
	const SCENE := "res://scenes/Main.tscn"
	var packed: PackedScene = null
	if ResourceLoader.load_threaded_request(SCENE) == OK:
		var prog: Array = []
		while true:
			var st: int = ResourceLoader.load_threaded_get_status(SCENE, prog)
			if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				var p: float = float(prog[0]) if not prog.is_empty() else 0.0
				_Loading.stage("Загрузка ресурсов…", 0.04 + 0.26 * p)
				await get_tree().process_frame
				continue
			if st == ResourceLoader.THREAD_LOAD_LOADED:
				packed = ResourceLoader.load_threaded_get(SCENE) as PackedScene
			break
	if packed == null:
		packed = load(SCENE) as PackedScene
	_Loading.stage("Подготовка карты…", 0.32)
	await get_tree().process_frame
	# Курсор на время синхронной сборки прячется (Main вернёт игровой)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	get_tree().change_scene_to_packed(packed)

## Экран загрузки (scripts/ui/LoadingScreen.gd): иллюстрация, полоса с
## процентами, советы и этапы. Висит на корне дерева и переживает смену
## сцены; закрывает его Main в конце _ready. Стенд ловит по счётчику
var loader_shown: int = 0

func _show_loader():
	var ls = _Loading.begin(get_tree(), "Подготовка ресурсов…")
	ls.set_target(0.03)
	loader_shown += 1
	return ls
