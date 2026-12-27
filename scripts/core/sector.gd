class_name Sector
extends RefCounted
## Сектор планеты: сетка клеток, биом, ресурсы, угроза, соседи.

var id: int = 0
## Координаты в упаковке секторов (columns x rows, offset-координаты таблицы).
var grid_pos: Vector2i = Vector2i.ZERO
## Этап 4: аксиальные координаты сектора на гексагональной карте (q, r).
var hex_pos: Vector2i = Vector2i.ZERO
var biome: String = "plains"
var width: int = 0
var height: int = 0
## Клетки построчно: индекс = y * width + x.
var cells: Array[SectorCell] = []
var neighbors: Array[int] = []
## Уровень угрозы сектора (0..1).
var threat: float = 0.0
## Базовые (стартовые) суммарные запасы по типам ресурсов.
var base_resources: Dictionary = {}
var is_capital: bool = false
## Владелец сектора: 0 — нейтральный, далее id фракции (этап 4).
var owner: int = 0
## Норы зайцев: [{id, sector_id, cell: Vector2i, spawn_timer: float}, ...].
## Генерируются вместе с картой (PlanetGenerator) и живут в состоянии сектора.
var dens: Array[Dictionary] = []


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height


func index(x: int, y: int) -> int:
	return y * width + x


func cell_at(x: int, y: int) -> SectorCell:
	if not in_bounds(x, y):
		return null
	return cells[y * width + x]


func cell_at_vec(pos: Vector2i) -> SectorCell:
	return cell_at(pos.x, pos.y)


## Все клетки, которые проходимы и не заняты (стартовые позиции и т.п.).
func walkable_cells() -> Array[SectorCell]:
	var out: Array[SectorCell] = []
	for c: SectorCell in cells:
		if c.passable:
			out.append(c)
	return out


func passable_count() -> int:
	var n: int = 0
	for c: SectorCell in cells:
		if c.passable:
			n += 1
	return n


## Суммарный текущий запас ресурса в секторе.
func total_resource(res_id: String) -> float:
	var total: float = 0.0
	for c: SectorCell in cells:
		if c.resource == res_id:
			total += c.amount
	return total
