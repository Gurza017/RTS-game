extends Mine
## ═════════════════════════════════════════════════════════════════════════════
## ЦИТАДЕЛЬ — ТОЧКА ЗАХВАТА СТАРОЙ КРЕПОСТИ (ТЗ 22.12.2026, ручка citadel_on)
## ═════════════════════════════════════════════════════════════════════════════
## Наследник рудника ради готового захвата: пехота одной стороны без чужих в
## радиусе — цитадель её, над ней поднимается штандарт цвета стороны. ИИ людей
## и орда берут её теми же путями, что рудник. Отличия: рабочих внутрь не
## принимает, золота не даёт, не ломается (цель — удержать, а не снести).
## ЗАДЕЛ ПОД УНИКАЛЬНЫЙ РЕСУРС: владелец получает «печать крепости» раз в
## SEAL_SEC удержания (GameManager.fort_seals, сигнал fort_seal_gained).
## Тратить печати пока не на что — под будущие заказы и улучшения.
const HOLD_RADIUS := 11.0
const HOLD_SEC := 10.0
const SEAL_SEC := 60.0
const FLAG_K := 4.0
## Полотнище орды — зелёное (шкала знамён 31.10); у рудников цвет берётся из набора стороны
const HORDE_CLOTH := Color(0.33, 0.66, 0.24)
const FLAG_RAISE_SEC := 1.6

var _seal_t: float = 0.0
var _flag_k: float = 1.0

func _configure_kind() -> void:
	building_id = "citadel"
	sprite_path = "res://assets/environment/stronghold/citadel.png"
	max_health  = _UCfg.building_stat("citadel", "max_hp", 5000.0)
	build_size  = _UCfg.building_size("citadel", Vector3(8.0, 3.0, 5.0))
	_base_name  = String(_UCfg.building_cfg("citadel").get("name", "Цитадель"))

func capture_radius() -> float:
	return HOLD_RADIUS

func capture_sec() -> float:
	return HOLD_SEC

func has_room() -> bool:
	return false

func needs_repair() -> bool:
	return false

func add_builder(w: Node) -> void:
	if w != null and is_instance_valid(w) and w.has_method("on_construction_finished"):
		w.call("on_construction_finished")

func income_per_sec() -> float:
	return 0.0

func take_damage(_amount: float, attacker: Node = null) -> void:
	# Не ломается, но удар по ней — тревога охране (сигнал рудника)
	if attacker != null and is_instance_valid(attacker) and attacker.get("faction") != null \
			and int(attacker.get("faction")) != faction and faction == Constants.FACTION_GOBLIN:
		_raise_alarm(int(attacker.get("faction")))

func _process_body(delta: float) -> void:
	super._process_body(delta)
	if _flag != null and is_instance_valid(_flag) and _flag_k < 1.0:
		_flag_k = minf(_flag_k + delta / FLAG_RAISE_SEC, 1.0)
		_place_flag()
	if is_neutral():
		return
	_seal_t += delta
	if _seal_t >= SEAL_SEC:
		_seal_t -= SEAL_SEC
		GameManager.add_fort_seal(faction)
		_refresh_name()

func _capture(f: int) -> void:
	_seal_t = 0.0
	_flag_k = 0.0
	super._capture(f)
	print("[ЦИТАДЕЛЬ] захвачена: сторона %d" % f)
	if GameManager.main != null and GameManager.main.get("hud") != null and is_instance_valid(GameManager.main.hud):
		if f == Constants.FACTION_PLAYER:
			GameManager.main.hud.show_notice("Цитадель наша! Штандарт поднят")
		elif f != Constants.FACTION_NEUTRAL and captures > 1:
			GameManager.main.hud.show_notice("Цитадель захвачена врагом")

func _refresh_sprite() -> void:
	pass            # картинка одна, состояний рудника нет

func _refresh_flag() -> void:
	super._refresh_flag()
	if faction == Constants.FACTION_GOBLIN and _flag != null and is_instance_valid(_flag):
		_flag.call("build_texture", _BannerArtM.faction_flag_texture(HORDE_CLOTH))
	_place_flag()

## Штандарт на верху рисунка; при захвате поднимается снизу за FLAG_RAISE_SEC
func _place_flag() -> void:
	if _flag == null or not is_instance_valid(_flag):
		return
	_flag.scale = Vector3.ONE * FLAG_K
	var top: float = maxf(_draw_top_y, 4.0)
	_flag.position = Vector3(float(_draw_cx), lerpf(top * 0.45, top * 0.92, _flag_k), float(_draw_z) + 0.15)

func _refresh_name() -> void:
	if is_neutral():
		display_name = "%s (ничья — удержите %d с)" % [_base_name, int(HOLD_SEC)]
	else:
		display_name = "%s — печатей крепости %d" % [_base_name, GameManager.fort_seal_count(faction)]
