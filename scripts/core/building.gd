class_name Building
extends RefCounted
## Постойка колонии (дом, ферма...). Создаётся как стройплощадка и становится готовой,
## когда ConstructionSystem накопит нужный объём работы.

var id: int = 0
var colony_id: int = 0
var type_id: String = ""
var sector_id: int = 0
## Центр-anchor здания (для многоcелочных — первая клетка footprint).
var cell: Vector2i = Vector2i.ZERO
## Размер footprint в гексах (1..6, из buildings.json) и все клетки footprint (центр первым).
var footprint: int = 1
var cells: Array[Vector2i] = []
var complete: bool = false
var work_done: float = 0.0
var work_required: float = 0.0

## Этап 5: производство в здании (recipes.json). recipe_id = "" — рецепт не выбран.
var recipe_id: String = ""
## Статус простоя для UI: "", "no input", "no worker", "stock full", "no recipe", "tech required".
var idle_reason: String = ""
## Накопленный прогресс рецепта в секундах.
var recipe_progress: float = 0.0
## Этап R: добывающее здание (рудник) исчерпало конечный запас гекса.
var exhausted: bool = false
## Этап R: вместимость рабочих мест и ячеек склада (из buildings.json, может расти от технологий).
var worker_slots: int = 1
var storage_slots: int = 1
## Ресурсы, лежащие непосредственно в здании: res_id -> количество.
var storage: Dictionary = {}


## Все клетки footprint (для старых/ручных зданий без cells — [cell]).
func footprint_cells() -> Array[Vector2i]:
	if not cells.is_empty():
		return cells.duplicate()
	var out: Array[Vector2i] = [cell]
	return out


func has_cell(pos: Vector2i) -> bool:
	if not cells.is_empty():
		return cells.has(pos)
	return pos == cell
