class_name SelectionModel
extends RefCounted
## Модель управления (этап 4): выделение юнитов, контрольные группы (Ctrl/Shift + 1..9),
## закладки камеры (Ctrl + F2..F8) и переключение подгрупп (Tab).
## Живёт отдельно от экрана, поэтому её легко тестировать без сцены.
## Только идентификаторы: экран сам читает юнитов из WorldState.

## Выбранные юниты (id, порядок — как выбирали).
var selected: Array[int] = []
## Контрольные группы: цифра 1..9 -> Array[int] (id юнитов).
var groups: Dictionary = {}
## Закладки камеры: слот F-клавиши -> {"sector": int, "pan": Vector2, "zoom": float}.
var bookmarks: Dictionary = {}

## Исходное выделение и порядок подгрупп, чтобы Tab ходил по кругу.
var _cycle_parent: Array[int] = []
var _cycle_types: Array[String] = []
var _cycle_index: int = 0
var _cycle_type_of: Dictionary = {}


# ---------------------------------------------------------------- Выделение

func clear() -> void:
	selected.clear()
	_reset_cycle()


func count() -> int:
	return selected.size()


func is_empty() -> bool:
	return selected.is_empty()


func has_unit(unit_id: int) -> bool:
	return selected.has(unit_id)


func select_units(ids: Array) -> void:
	selected.clear()
	for v: Variant in ids:
		var id: int = int(v)
		if id > 0 and not selected.has(id):
			selected.append(id)
	_reset_cycle()


## Добавить к выделению (Shift+ЛКМ / Shift+рамка) без дублей.
func add_units(ids: Array) -> void:
	for v: Variant in ids:
		var id: int = int(v)
		if id > 0 and not selected.has(id):
			selected.append(id)
	_reset_cycle()


func toggle_unit(unit_id: int) -> void:
	if unit_id <= 0:
		return
	if selected.has(unit_id):
		selected.erase(unit_id)
	else:
		selected.append(unit_id)
	_reset_cycle()


## Убрать из выделения и групп юнитов, которых больше нет в мире (погибли/удалены).
## existing — словарь id -> Unit (WorldState.units).
func prune(existing: Dictionary) -> void:
	var kept: Array[int] = []
	for id: int in selected:
		if existing.has(id):
			kept.append(id)
	selected = kept
	for digit: Variant in groups.keys():
		var live: Array[int] = []
		for id: int in (groups[digit] as Array):
			if existing.has(id):
				live.append(int(id))
		if live.is_empty():
			groups.erase(digit)
		else:
			groups[digit] = live
	_reset_cycle()


# ---------------------------------------------------------------- Контрольные группы

## Ctrl + цифра: назначить выбранных в группу (старая группа заменяется).
func assign_group(digit: int, ids: Array) -> void:
	if digit < 1 or digit > 9:
		return
	var out: Array[int] = []
	for v: Variant in ids:
		var id: int = int(v)
		if id > 0 and not out.has(id):
			out.append(id)
	if out.is_empty():
		groups.erase(digit)
	else:
		groups[digit] = out


## Shift + цифра: добавить выбранных к уже существующей группе.
func add_to_group(digit: int, ids: Array) -> void:
	if digit < 1 or digit > 9:
		return
	var cur: Array[int] = group_of(digit)
	for v: Variant in ids:
		var id: int = int(v)
		if id > 0 and not cur.has(id):
			cur.append(id)
	if not cur.is_empty():
		groups[digit] = cur


func group_of(digit: int) -> Array[int]:
	var out: Array[int] = []
	var raw: Variant = groups.get(digit, null)
	if raw is Array:
		for v: Variant in (raw as Array):
			out.append(int(v))
	return out


func has_group(digit: int) -> bool:
	return not group_of(digit).is_empty()


## Цифра: выбрать группу. Возвращает id группы (пусто — группы нет).
func select_group(digit: int) -> Array[int]:
	var ids: Array[int] = group_of(digit)
	if ids.is_empty():
		return ids
	select_units(ids)
	return ids


# ---------------------------------------------------------------- Закладки камеры

func save_bookmark(slot: int, sector: int, pan: Vector2, zoom: float) -> void:
	bookmarks[slot] = {"sector": sector, "pan": pan, "zoom": zoom}


func bookmark(slot: int) -> Dictionary:
	return bookmarks.get(slot, {}) as Dictionary


func has_bookmark(slot: int) -> bool:
	return not bookmark(slot).is_empty()


# ---------------------------------------------------------------- Подгруппы (Tab)

func _reset_cycle() -> void:
	_cycle_parent.clear()
	_cycle_types.clear()
	_cycle_index = 0
	_cycle_type_of.clear()


## Tab: переключить выделение на следующую подгруппу одного типа.
## type_of — словарь id юнита -> строка типа (например type_id из Unit).
## Возвращает id юнитов активной подгруппы.
func cycle_subgroup(type_of: Dictionary) -> Array[int]:
	if selected.is_empty():
		return selected
	var first_pass: bool = _cycle_parent.is_empty()
	if first_pass:
		_cycle_parent = selected.duplicate()
		_cycle_type_of = type_of.duplicate()
		_cycle_types.clear()
		for id: int in _cycle_parent:
			var t: String = String(_cycle_type_of.get(id, ""))
			if not _cycle_types.has(t):
				_cycle_types.append(t)
		_cycle_index = 0
	if _cycle_types.size() <= 1:
		return selected
	if not first_pass:
		_cycle_index = (_cycle_index + 1) % _cycle_types.size()
	var want: String = _cycle_types[_cycle_index]
	var out: Array[int] = []
	for id: int in _cycle_parent:
		if String(_cycle_type_of.get(id, "")) == want:
			out.append(id)
	selected = out
	return selected


## Сколько подгрупп в текущем выделении (для подсказки «1/2»).
func subgroup_count() -> int:
	return maxi(1, _cycle_types.size())


func subgroup_index() -> int:
	return _cycle_index
