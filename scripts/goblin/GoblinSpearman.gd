extends Unit
const _GSOpt := preload("res://scripts/perf_config.gd")

## ═══════════════════════════════════════════════════════════════════════════
## ГОБЛИН-КОПЕЙЩИК
## ═══════════════════════════════════════════════════════════════════════════
## Обычный Unit без единой особой ветки: весь бой, движение, строй, ветеранство,
## туман и общая отрисовка достаются ему от базы даром — ровно этого и требует
## задание («использует ВСЕ базовые механики»). Своего здесь только две вещи:
## набор спрайт-лент и ротация двух ударов.
##
## ПОЧЕМУ ОН НЕ ПРОХОДИТ СКВОЗЬ СТРОЙ КОПЕЙЩИКОВ. Не потому, что здесь что-то
## для этого написано, а потому, что здесь НЕ написано исключений: блокировку
## шага чужим строем делает пакетный проход (ArmyCore.BatchMove), и обходят её
## только два признака — отход (retreating) и «коридор чист» (F_CLEAR_ENEMY),
## которые гоблин получает на общих основаниях. Отдельная оговорка потребовалась
## в другом месте: сетка соседей раньше делила мир на ДВЕ стороны, и третья
## фракция молча склеивалась с красными — см. ArmyCore.Factions.

const _SSParser := preload("res://scripts/SpriteSheetParser.gd")
const _GobCfgV  := preload("res://scripts/goblin/goblin_config.gd")

## Каталог гоблинских лент. Имя папки — С ЗАГЛАВНОЙ, ровно как на диске:
## PCK регистрозависим на всех ОС
const SHEET_DIR := "res://assets/factions/Goblin/"

## Ленты. Ключи — те же имена анимаций, что у людей (idle/walk/attack1/attack2),
## поэтому базовый автомат внешности работает без переопределений
const SHEETS := {
	"idle":    "Spear Goblin_Idle.png",
	"walk":    "Spear Goblin_Run.png",
	"attack1": "Spear Goblin_Attack Fast.png",
	"attack2": "Spear Goblin_Attack Strong.png",
}

## Каждый четвёртый удар — «Attack Strong». Та же ротация 3+1, что у мечника:
## два разных удара в спрайтах обязаны отличаться и в цифрах, иначе вторая
## лента — просто другая картинка того же самого
const STRONG_EVERY := 4

var _strong_damage: float = 20.0
var _combo_step: int = 0

func _ready() -> void:
	_apply_config_stats("goblin_spearman")
	_strong_damage = _UStats.stat("goblin_spearman", "attack_2", attack_damage * 2.0)
	display_name = "Гоблин-копейщик"
	super._ready()
	_setup_visual()
	_base_move_speed = move_speed

## ── БЕГ (ТЗ 18.09.2026, п. 4) ─────────────────────────────────────────────
## Есть цель — гоблин бежит на +30 % (GOBLIN_RUN_MULT) и врезается в ряды;
## цель снята — шаг прежний. Переключается ПО СОБЫТИЮ (set_attack_target), а
## не в тике: ведомый ядром боец в GDScript-тик не входит. Кэш скорости
## (Unit._base_speed) ключуется на move_speed, строку ядра обновляет тот же
## _soa_push_stats, что у тролля (TROLL_COMBAT_SPEED_MULT)
var _base_move_speed: float = 0.0

func set_attack_target(target: Node3D) -> void:
	super.set_attack_target(target)
	_sync_run_speed()

func _sync_run_speed() -> void:
	if _base_move_speed <= 0.0:
		return
	var want: float = _base_move_speed * (_GobCfgV.GOBLIN_RUN_MULT
		if attack_target != null else 1.0)
	if not is_equal_approx(want, move_speed):
		move_speed = want
		_soa_push_stats()

func is_running() -> bool:
	return _base_move_speed > 0.0 and move_speed > _base_move_speed + 0.01

func _strike_damage() -> float:
	_combo_step += 1
	var dmg: float = attack_damage
	if _combo_step >= STRONG_EVERY:
		_combo_step = 0
		_play_attack_anim("attack2", 600)
		dmg = _strong_damage
	else:
		_play_attack_anim("attack1", 380)
	# ── «ЗАЗУБРЕННЫЕ ПИКИ» (кузница гоблинов, ТЗ 28.10.2026) ────────────────
	# Урон по крупной цели — конница (charge_range > 0), туша, тролль:
	# Unit.giant_class — ×(1 + bonus_giant_melee); тот же приём, что «Приём
	# копья» у копейщика людей (Spearman._strike_damage), но по своему роду
	var tgt = attack_target
	if tgt != null and is_instance_valid(tgt) and tgt is Unit and (tgt as Unit).giant_class():
		var gm: float = GameManager.unit_bonus(faction, stat_id, "bonus_giant_melee")
		if gm > 0.0:
			dmg *= 1.0 + gm
	return dmg

## ── ЛИЧНЫЙ ГАБАРИТ ─────────────────────────────────────────────────────────
## Спрайт гоблина в SIZE_SCALE раз крупнее людского, и общая на всю армию
## Unit.SEP_MIN_DIST оставляла бы орду слипшейся в сплошной ковёр. Раздвигать
## ради этого ВСЮ пехоту нельзя — у людей строй выверен по своим числам,
## поэтому радиус личный, колонкой в солвере (ArmySoA.set_sep_radius)
func sep_radius() -> float:
	return SEP_MIN_DIST * _GobCfgV.SIZE_SCALE

func _sfx_swing() -> String:
	return "spear_hit"

## ГОЛОСА ОРДЫ (спринт 18): крики атаки вперемешку с расстройкой высоты и
## громкости (см. AudioManager.SFX_LIMITS goblin_attack), смерть — свой сэмпл
## с ±0.08 к высоте. Шанс на удар — общий (Unit.SHOUT_CHANCE): жребий идёт из
## того же потока, что и у людей, и число вызовов не меняется — иначе
## сеяные стенды орды (qa_gnoll_fix) поехали бы от одной смены порога
const GOBLIN_SHOUT_CHANCE := SHOUT_CHANCE

func _sfx_shout() -> String:
	return "goblin_attack"

## Грюнты пака (ТЗ 19.09.2026): визги и хрюканье — на удар, урон и марш
func _sfx_grunt() -> String:
	return "goblin_grunt"

func _sfx_hurt() -> String:
	return "goblin_grunt"

func _sfx_move_grunt() -> String:
	return "goblin_grunt"

func _shout_chance() -> float:
	return GOBLIN_SHOUT_CHANCE

func _sfx_death() -> String:
	return "goblin_death"

func _sfx_hit() -> String:
	return "sword_hit"

func _setup_visual() -> void:
	# Ленты ударов НЕ зациклены: удар проигрывается один раз и возвращает бойца
	# в idle/walk — это третий аргумент build_sprite_from_map
	var asp: AnimatedSprite3D = _SSParser.build_sprite_from_map(
		SHEET_DIR, SHEETS, ["attack1", "attack2"])
	if asp == null:
		# Ассетов нет — остаётся процедурный примитив базы. Падать нельзя:
		# правило проекта — отсутствующий ассет не роняет игру
		push_warning("GoblinSpearman: ленты не найдены в %s" % SHEET_DIR)
		return
	for child in get_children():
		if child is MeshInstance3D and child != selection_ring:
			child.visible = false
	_apply_goblin_scale(asp)
	add_child(asp)
	_active_sprite = asp

## ── СВОЙ МАСШТАБ И ЧЕСТНАЯ ПРИВЯЗКА К ЗЕМЛЕ ────────────────────────────────
## Общий размер пикселя (0.0108) подобран под кадры людей; у гоблина кадр
## крупнее (256 против 192-320), а рисунок в нём другой пропорции — при общем
## числе гоблин выходил ШИРЕ человека, будучи ниже его. Разбор и вывод числа —
## в goblin_config.PIXEL_SIZE.
##
## Высота центра спрайта пересчитывается ПО САМОЙ ЛЕНТЕ, а не берётся
## константой: константа 0.42 подобрана под старый размер пикселя, и с новым
## гоблин ушёл бы ногами под землю. Формула та же, по которой стенд qa_ring
## проверяет привязку: центр = (полкадра - прозрачный низ) x размер пикселя
func _apply_goblin_scale(asp: AnimatedSprite3D) -> void:
	asp.pixel_size = _GobCfgV.PIXEL_SIZE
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
	var pad: int = _anim_bottom_px(first)
	asp.position.y = (fh * 0.5 - float(pad)) * asp.pixel_size

## ── СТЕНКА КОПИЙ ПРОТИВ КОННИЦЫ ────────────────────────────────────────────
## Копейщик — единственный род войск, который держит лобовой навал: кабан
## налетает на выставленные копья и получает контрудар вместо того, чтобы смять
## строй (см. Unit._charge_impact). Свойство РОДА ВОЙСК, а не стойки: копья
## опущены навстречу коннице и в «атаке» — иначе фаланга была бы беззащитна
## ровно в тот момент, когда идёт вперёд.
## С фланга и с тыла не работает вовсе, и это главное: копья смотрят в одну
## сторону, обойти строй конница по-прежнему обязана уметь
func repels_charge() -> bool:
	# ТЗ 13.11.2026: у гоблинов-копейщиков стоппера конницы нет — конница
	# сминает и топчет их, как любую пехоту (ручка goblin_spear_no_stop)
	return not _GSOpt.goblin_spear_no_stop
