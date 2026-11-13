extends Building
## КОНЮШНЯ (ТЗ 09.11.2026, второе письмо) — нанимает тяжёлых всадников.
##
## Открывается улучшением замка «Конные дворы» (unit_stats_config.ECO_UPGRADES,
## building_tech). Цена, время и размер отряда — TRAINING["stable"]; запас
## жизни, габарит и цена постройки — BUILDINGS["stable"]. Кода найма здесь
## нет: всё делает Building.train_from_config. Рисунок —
## tools/make_new_building_art.py. Без class_name — как у Стрелковой.

const _UCfg := preload("res://scripts/unit_stats_config.gd")

func _ready() -> void:
	building_id   = "stable"
	sprite_path   = ""
	max_health    = _UCfg.building_stat("stable", "max_hp", 4000.0)
	build_size    = _UCfg.building_size("stable", Vector3(3.5, 2.2, 3.5))
	display_name  = String(_UCfg.building_cfg("stable").get("name", "Конюшня"))
	# Численность — из конфига (ТЗ 11.11.2026: 30), фронт широкий — 10 в ряд
	squad_size    = _UCfg.SQUAD_SIZE_HORSEMEN
	squad_cols    = 10
	super._ready()
