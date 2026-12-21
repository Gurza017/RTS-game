extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## «УЛУЧШЕНИЕ ГОТОВО»: ОДНА ТОЧКА ДЛЯ ВСЕХ ПОСТРОЕК (ТЗ 07.12.2026)
## ═══════════════════════════════════════════════════════════════════════════
## Сюда сходятся все завершения работ игрока ПО ТАЙМЕРУ: исследование кузницы
## (Smithy._process; у сетевого клиента — событие хоста), улучшения хозяйства
## и замка (eco_tick), ранг рыцарей (keep_vet_tick), укрепление башни и
## баллиста (Tower). Загрузка сохранения сюда не заходит: она ставит ступени
## через finish_research/eco_set_level/fort_apply мимо таймеров. Звук — по роду
## постройки (AudioManager.upgrade_done), ручка perf_config.upg_done_snd.
## Здесь же — общий для значка и звука вопрос «у какой постройки живёт ветка».
const _Opt := preload("res://scripts/perf_config.gd")
const _UCfg := preload("res://scripts/unit_stats_config.gd")

## Стендам: журнал [сторона, род] всех завершений (и чужих, и при выключенной ручке)
static var log: Array = []

## Постройка, в которой покупается ветка eco_* ("" — неизвестна)
static func eco_site_id(key: String) -> String:
	for bid in _UCfg.ECO_UPGRADE_SITES:
		if key in (_UCfg.ECO_UPGRADE_SITES[bid] as Array):
			return String(bid)
	if key in _UCfg.CASTLE_TECHS:
		return "castle"
	if key.begins_with("train_"):
		var unit: String = key.substr(6)
		for bid2 in _UCfg.TRAIN_UPG_BUILDINGS:
			if not _UCfg.train_cfg(String(bid2), unit).is_empty():
				return String(bid2)
	return ""

## Род оповещения для ветки eco_* (склад — по ресурсу)
static func eco_kind(key: String) -> String:
	var bid: String = eco_site_id(key)
	if bid == "storehouse":
		return "storehouse_" + key
	return bid if bid != "" else "castle"

## Работы закончены. kind — ключ AudioManager.UPG_RECIPES
static func done(faction: int, kind: String) -> void:
	log.append([faction, kind])
	if log.size() > 64:
		log.pop_front()
	if not _Opt.upg_done_snd or faction != Constants.FACTION_PLAYER:
		return
	AudioManager.upgrade_done(kind)
