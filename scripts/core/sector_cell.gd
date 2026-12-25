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

## Задел под туман войны (этап 3): id фракций, видевших клетку.
var explored_by: Array[int] = []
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
	return occupant_id == 0


func is_walkable() -> bool:
	return passable and occupant_id == 0


## Очистить точку ресурса (используется, например, при размещении столицы).
func clear_resource() -> void:
	resource = ""
	amount = 0.0
	max_amount = 0.0
	weight = 1.0
