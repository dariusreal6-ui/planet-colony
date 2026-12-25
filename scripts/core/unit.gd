class_name Unit
extends RefCounted
## Юнит (этап 1: только позиция и движение; бой/навыки — этапы 2–3).

var id: int = 0
var owner: int = 1
var sector_id: int = 0
## Текущая клетка (целочисленная, для логики и поиска пути).
var cell: Vector2i = Vector2i.ZERO
## Путь, по которому идёт юнит: список клеток БЕЗ текущей позиции.
var path: Array[Vector2i] = []
## Прогресс перехода к следующей клетке пути (0..1).
var move_progress: float = 0.0
## Скорость в клетках в секунду.
var speed: float = 2.0
## Плавная позиция в координатах клеток сектора (для отрисовки).
var render_pos: Vector2 = Vector2.ZERO
var hp: float = 100.0
var max_hp: float = 100.0


func is_moving() -> bool:
	return not path.is_empty()


func next_cell() -> Vector2i:
	if path.is_empty():
		return cell
	return path[0]


func clear_orders() -> void:
	path.clear()
	move_progress = 0.0
	render_pos = Vector2(cell.x, cell.y)
