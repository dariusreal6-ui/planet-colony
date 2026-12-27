class_name Planet
extends RefCounted
## Планета: сетка секторов, столица. Чистые данные, без узлов сцены.

var seed_value: int = 0
var columns: int = 0
var rows: int = 0
var width: int = 0
var height: int = 0
## Секторы построчно: индекс = row * columns + col.
var sectors: Array[Sector] = []
var capital_sector_id: int = -1
## Клетка столицы внутри столичного сектора.
var capital_cell: Vector2i = Vector2i.ZERO
## Стартовая клетка колонии (случайная от seed, с wood+iron+berries в радиусе <= 2).
## Для совместимости совпадает с capital_cell; capital_sector_id — со start_sector_id.
var start_cell: Vector2i = Vector2i.ZERO
var start_sector_id: int = -1


func sector_at(col: int, row: int) -> Sector:
	if col < 0 or row < 0 or col >= columns or row >= rows:
		return null
	return sectors[row * columns + col]


## Этап 4: сектор по аксиальным координатам гекса (q, r). null — такого сектора нет.
func sector_at_hex(hex: Vector2i) -> Sector:
	for s: Sector in sectors:
		if s.hex_pos == hex:
			return s
	return null


## Этап 4: аксиальные координаты всех секторов (для гексагональной отрисовки карты).
func hexes() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for s: Sector in sectors:
		out.append(s.hex_pos)
	return out


func get_sector(sector_id: int) -> Sector:
	if sector_id < 0 or sector_id >= sectors.size():
		return null
	return sectors[sector_id]


func capital_sector() -> Sector:
	return get_sector(capital_sector_id)


## Суммарные запасы ресурса по всей планете.
func total_resource(res_id: String) -> float:
	var total: float = 0.0
	for s: Sector in sectors:
		total += s.total_resource(res_id)
	return total


## Мировые координаты клетки -> (сектор, локальная клетка).
func world_cell_to_local(col: int, row: int) -> Dictionary:
	var sx: int = col / width if width > 0 else 0
	var sy: int = row / height if height > 0 else 0
	var sector: Sector = sector_at(sx, sy)
	if sector == null:
		return {}
	return {"sector_id": sector.id, "cell": Vector2i(col % width, row % height)}


func local_cell_to_world(sector: Sector, cell: Vector2i) -> Vector2i:
	return Vector2i(sector.grid_pos.x * width + cell.x, sector.grid_pos.y * height + cell.y)
