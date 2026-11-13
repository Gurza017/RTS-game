extends Building
## ОСАДНАЯ МАСТЕРСКАЯ (ТЗ 09.11.2026, второе письмо) — нанимает катапульты.
##
## Открывается улучшением замка «Осадное дело» (unit_stats_config.ECO_UPGRADES,
## building_tech). Цена, время и размер отряда — TRAINING["siege_workshop"]; запас
## жизни, габарит и цена постройки — BUILDINGS["siege_workshop"]. Кода найма здесь
## нет: всё делает Building.train_from_config. Рисунок —
## tools/make_new_building_art.py. Без class_name — как у Стрелковой.

const _UCfg := preload("res://scripts/unit_stats_config.gd")

func _ready() -> void:
	building_id   = "siege_workshop"
	sprite_path   = ""
	max_health    = _UCfg.building_stat("siege_workshop", "max_hp", 4000.0)
	build_size    = _UCfg.building_size("siege_workshop", Vector3(3.5, 2.2, 3.5))
	display_name  = String(_UCfg.building_cfg("siege_workshop").get("name", "Осадная мастерская"))
	squad_size    = 3
	squad_cols    = 3
	super._ready()
