extends RefCounted
## ── ПОСТОЯННЫЕ НАСТРОЙКИ ИЗ ПЕСОЧНИЦЫ (ТЗ 18.11.2026, кнопка «КОНФИГ») ─────
## Песочница по кнопке «КОНФИГ» пишет текущие числа эквалайзера в
## user://game_tuning.json; обычная партия читает файл при старте игры
## (GameManager._ready) и живёт на этих числах постоянно:
##   • statics — статические ручки скриптов («путь::имя» → значение);
##   • cavalry / stats — поля бойцов рода (ставятся в Unit._apply_config_stats);
##   • pen — пробитие брони рода (GameManager.sandbox_pen).
## Удалить файл — вернуть числа конфигов. СТЕНДЫ ФАЙЛ НЕ ЧИТАЮТ (headless и
## любая сцена res://qa_*): они меряют конфиг, а не числа владельца;
## принудительно — `-- tuning=1`.
const PATH := "user://game_tuning.json"
const INT_FIELDS := ["charge_hit_limit", "charge_row_kill"]

## Есть ли что ставить бойцам (одна проверка bool на рождение бойца)
static var active: bool = false
static var _units: Dictionary = {}     # род -> {поле: значение}
static var applied_statics: int = 0
static var loaded: bool = false

static func _skip_here() -> bool:
	var args: PackedStringArray = OS.get_cmdline_args() + OS.get_cmdline_user_args()
	for a in args:
		if String(a) == "tuning=1":
			return false
	if DisplayServer.get_name() == "headless":
		return true
	for a2 in args:
		if String(a2).find("res://qa_") >= 0:
			return true
	return false

## Прочитать файл и поставить числа. force — без оглядки на стенд
static func load_and_apply(force: bool = false) -> int:
	active = false
	_units.clear()
	applied_statics = 0
	loaded = false
	if not force and _skip_here():
		return 0
	if not FileAccess.file_exists(PATH):
		return 0
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return 0
	var d: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(d) != TYPE_DICTIONARY:
		return 0
	var doc: Dictionary = d
	var st: Variant = doc.get("statics")
	if typeof(st) == TYPE_DICTIONARY:
		for key in st:
			var parts: PackedStringArray = String(key).split("::")
			var tv: int = typeof(st[key])
			if parts.size() != 2 or (tv != TYPE_FLOAT and tv != TYPE_INT and tv != TYPE_BOOL):
				continue
			if not ResourceLoader.exists(parts[0]):
				continue
			var scr: Variant = load(parts[0])
			if scr == null:
				continue
			var cur: Variant = (scr as Object).get(parts[1])
			if cur == null:
				continue
			match typeof(cur):
				TYPE_INT: (scr as Object).set(parts[1], int(round(float(st[key]))))
				TYPE_BOOL: (scr as Object).set(parts[1], bool(st[key]))
				TYPE_FLOAT: (scr as Object).set(parts[1], float(st[key]))
				_: continue
			applied_statics += 1
	for sect in ["cavalry", "stats"]:
		var u: Variant = doc.get(sect)
		if typeof(u) != TYPE_DICTIONARY:
			continue
		for kind in u:
			if typeof(u[kind]) != TYPE_DICTIONARY:
				continue
			var acc: Dictionary = _units.get_or_add(String(kind), {})
			for fld in (u[kind] as Dictionary):
				var v: Variant = (u[kind] as Dictionary)[fld]
				if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
					acc[String(fld)] = float(v)
	var pen: Variant = doc.get("pen")
	if typeof(pen) == TYPE_DICTIONARY:
		for kp in pen:
			GameManager.sandbox_pen[String(kp)] = float(pen[kp])
	active = not _units.is_empty()
	loaded = true
	print("GameTuning: постоянные настройки из песочницы — ручек %d, родов %d (%s)" % [
		applied_statics, _units.size(), ProjectSettings.globalize_path(PATH)])
	return applied_statics + _units.size()

## Поля рода — бойцу (зовёт Unit._apply_config_stats последней строкой)
static func apply_unit(u: Object, kind: String) -> void:
	var o: Variant = _units.get(kind)
	if o == null:
		return
	for fld in (o as Dictionary):
		if String(fld) in INT_FIELDS:
			u.set(String(fld), int(round(float((o as Dictionary)[fld]))))
		else:
			u.set(String(fld), float((o as Dictionary)[fld]))

static func write(doc: Dictionary) -> bool:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(doc, "\t"))
	f.close()
	return true

static func remove_file() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	active = false
	_units.clear()
	loaded = false
