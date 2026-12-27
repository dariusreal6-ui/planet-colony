class_name SectorCell
extends RefCounted
## Клетка сектора: рельеф, высота, проходимость и точка ресурса.

var x: int = 0
var y: int = 0
var terrain: String = "land"
var height: int = 0
var passable: bool = true

## Тип ресурса в клетке ("" — пусто). Опустошённая жила/роща сохраняет тип с amount == 0,
## чтобы формула восстановления могла её восстановить.
var resource: String = ""
var amount: float = 0.0
var max_amount: float = 0.0
## Множитель точки m_i: 1.0 — обычная клетка, 4.0 — богатая жила.
var weight: float = 1.0

## Занятость клетки (юнит или здание). 0 — свободна.
var occupant_id: int = 0
var occupant_kind: String = ""
## v16: в клетке может стоять до MAX_UNITS_PER_CELL = 10 юнитов (200 на сектор
## на владельца — см. WorldState/GameData max_units_per_sector); юниты могут входить в здание.
## Для здания occupant_id/occupant_kind хранят само здание, unit_ids — вошедших юнитов.
const MAX_UNITS_PER_CELL: int = 10
var unit_ids: Array[int] = []
## Исчерпанный рудник закрыт для входа новых юнитов; вышедшие могут покинуть клетку.
var entry_blocked: bool = false

## v17: туман войны. explored_by — память (кого клетка когда-либо видела/разведана),
## visible_by — текущая видимость (id игроков, чьи юниты/колонии/здания видят клетку).
var explored_by: Array[int] = []
var visible_by: Array[int] = []
## Этап 5: предметы, выпавшие на клетку (смерть колониста оставляет экипировку на месте).
var dropped_items: Array[String] = []


func has_resource() -> bool:
	return resource != "" and amount > 0.0


## Забрать ресурс из клетки. Возвращает фактически взятое количество; запас не уходит в минус.
func take_resource(requested: float) -> float:
	var want: float = maxf(requested, 0.0)
	var taken: float = minf(want, maxf(amount, 0.0))
	amount = maxf(amount - taken, 0.0)
	return taken


## Добавить ресурс в клетку с ограничением по максимуму. Возвращает фактически добавленное.
func add_resource(add: float) -> float:
	var want: float = maxf(add, 0.0)
	if max_amount <= 0.0:
		return 0.0
	var added: float = minf(want, maxf(max_amount - amount, 0.0))
	amount = minf(amount + added, max_amount)
	return added


func is_free() -> bool:
	return occupant_id == 0 and unit_ids.is_empty()


func is_walkable() -> bool:
	return passable and can_unit_enter()


func can_unit_enter(limit: int = MAX_UNITS_PER_CELL) -> bool:
	if not passable or entry_blocked:
		return false
	# Старые данные могли выставить occupant_id юнита напрямую, без списка.
	if occupant_kind == "unit" and occupant_id != 0 and not unit_ids.has(occupant_id):
		return false
	return unit_ids.size() < maxi(1, limit)


func add_unit(unit_id: int, limit: int = MAX_UNITS_PER_CELL) -> bool:
	if unit_id <= 0 or not can_unit_enter(limit):
		return false
	if unit_ids.has(unit_id):
		return true
	unit_ids.append(unit_id)
	if occupant_kind == "":
		occupant_kind = "unit"
		occupant_id = unit_ids[0]
	return true


func remove_unit(unit_id: int) -> void:
	unit_ids.erase(unit_id)
	if occupant_kind == "unit":
		if unit_ids.is_empty():
			occupant_id = 0
			occupant_kind = ""
		else:
			occupant_id = unit_ids[0]


## Очистить точку ресурса (используется, например, при размещении столицы).
func clear_resource() -> void:
	resource = ""
	amount = 0.0
	max_amount = 0.0
	weight = 1.0
