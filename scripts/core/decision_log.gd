class_name DecisionLog
extends RefCounted
## Журнал решений (этап 2, только отладка): последние ≤ LIMIT записей о том, почему
## колонист что-то делает или чего-то не делает. Каждая запись:
##   {"tick": int, "unit": int, "kind": String, "reason": String}
## Журнал не влияет на симуляцию и НЕ входит в state_hash (это UI-подсказка для отладки):
## его можно очистить или потерять без изменения мира.

const LIMIT: int = 50

var _entries: Array[Dictionary] = []


## Добавить запись. Если та же причина у того же юнита уже последняя в журнале,
## запись не дублируется — обновляется только тик, чтобы журнал не забивался
## одной и той же строкой каждую секунду.
func add(tick: int, unit_id: int, kind: String, reason: String) -> void:
	if reason == "":
		return
	if not _entries.is_empty():
		var last: Dictionary = _entries[_entries.size() - 1]
		if int(last.get("unit", -1)) == unit_id and String(last.get("kind", "")) == kind and String(last.get("reason", "")) == reason:
			last["tick"] = tick
			return
	var entry: Dictionary = {"tick": tick, "unit": unit_id, "kind": kind, "reason": reason}
	_entries.append(entry)
	while _entries.size() > LIMIT:
		_entries.pop_front()


func size() -> int:
	return _entries.size()


func entries() -> Array[Dictionary]:
	return _entries


func clear() -> void:
	_entries.clear()


## Последние записи текстом (для отладочной панели): «tick 1234  юнит 3  [kind] reason».
func text(limit: int = LIMIT) -> String:
	if _entries.is_empty():
		return ""
	var start: int = maxi(0, _entries.size() - maxi(1, limit))
	var lines: PackedStringArray = PackedStringArray()
	for i: int in range(start, _entries.size()):
		var e: Dictionary = _entries[i]
		lines.append("%d  юнит %d  [%s] %s" % [
			int(e.get("tick", 0)), int(e.get("unit", 0)),
			String(e.get("kind", "")), String(e.get("reason", ""))])
	return "\n".join(lines)


## Последняя запись для юнита ("" — нет). Используется панелью колониста.
func last_for_unit(unit_id: int) -> String:
	for i: int in range(_entries.size() - 1, -1, -1):
		if int(_entries[i].get("unit", 0)) == unit_id:
			return String(_entries[i].get("reason", ""))
	return ""
