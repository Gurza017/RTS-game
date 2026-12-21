extends RefCounted
## ═══════════════════════════════════════════════════════════════════════════
## ЗАСТРЯВШИЕ РАБОЧИЕ ИГРОКА — КУЧКАМИ (ТЗ 17.12.2026, блок 2, ручка
## perf_config.worker_stuck_mark)
## ═══════════════════════════════════════════════════════════════════════════
## Рабочий «завис» — Worker.stuck_probe: остался без дела после выработки жилы
## либо идёт/несёт груз/подходит к стройке и STUCK_MARK_MS не сходит с места.
## Здесь они собираются в кучки (GROUP_R): один красный «?» на кучку
## (scripts/fx/StateMarkers.gd) и круглая кнопка на левой панели (HUD), клик
## по ней ведёт камеру по кучкам по кругу.
## Пересчёт — не чаще SCAN_MS игровых мс, обходом группы рабочих игрока;
## читатели зовут refresh() сами (значки — раз в 0.25 с, HUD — раз в 0.5 с).
const _Opt := preload("res://scripts/perf_config.gd")

const SCAN_MS := 400
const GROUP_R := 9.0
const MAX_GROUPS := 8
## Подсказка у значка и у кнопки
const TIP := "Не знают, чем заняться"
const TIP_BTN := "Рабочие не знают, чем заняться. Клик — показать (ещё клик — следующая группа)"

## Центры кучек (XZ, y = 0) и число рабочих в каждой
static var centres: Array = []
static var counts: PackedInt32Array = PackedInt32Array()
## Сами рабочие по кучкам (стендам и выделению)
static var members: Array = []
static var total: int = 0
static var scans: int = 0
static var _scan_ms: int = -1000000
static var _cycle: int = 0

static func reset() -> void:
	centres = []
	counts = PackedInt32Array()
	members = []
	total = 0
	_scan_ms = -1000000
	_cycle = 0

static func group_count() -> int:
	return centres.size()

## Пересчитать, если прошло SCAN_MS (force — сразу; стендам)
static func refresh(tree: SceneTree, force: bool = false) -> void:
	var now: int = Unit.game_ms()
	if not force and now - _scan_ms < SCAN_MS and now >= _scan_ms:
		return
	_scan_ms = now
	scans += 1
	centres = []
	members = []
	counts = PackedInt32Array()
	total = 0
	if not _Opt.worker_stuck_mark or tree == null:
		return
	for n in tree.get_nodes_in_group("player_units"):
		if n == null or not is_instance_valid(n):
			continue
		var w := n as Worker
		if w == null or not w.stuck_probe(now):
			continue
		var p: Vector3 = w.global_position
		p.y = 0.0
		var gi: int = -1
		for i in range(centres.size()):
			var c: Vector3 = centres[i]
			if (c.x - p.x) * (c.x - p.x) + (c.z - p.z) * (c.z - p.z) <= GROUP_R * GROUP_R:
				gi = i
				break
		if gi < 0:
			if centres.size() >= MAX_GROUPS:
				continue
			centres.append(p)
			counts.append(1)
			members.append([w])
		else:
			# Центр — среднее по кучке
			var k: int = counts[gi]
			centres[gi] = ((centres[gi] as Vector3) * float(k) + p) / float(k + 1)
			counts[gi] = k + 1
			(members[gi] as Array).append(w)
		total += 1

## Точка следующей кучки для камеры (Vector3.INF — застрявших нет)
static func next_focus() -> Vector3:
	if centres.is_empty():
		return Vector3.INF
	if _cycle >= centres.size():
		_cycle = 0
	var c: Vector3 = centres[_cycle]
	_cycle = (_cycle + 1) % centres.size()
	return c
