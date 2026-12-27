class_name SectorPortals
extends RefCounted
## Этап E: геометрия автоматических переходов между соседними секторами-гексами.
## Каждый сектор — локальная гекс-мозаика радиуса 8. Центры соседних секторов на планете
## отстоят на один аксиальный шаг; локальный мир повторяется через SPAN = width гексов.
## Переход через грань в направлении dir: p' = p - SPAN * dir (в аксиальных координатах
## относительно центра), обратный переход из соседнего сектора в направлении -dir возвращает p.

## Центр острова в offset (9;9) даёт радиус 9: 2*9-1 = 17 аксиальных шагов между парными
## клетками соседних секторов (для 16×16 радиуса 8 было 2*8-1 = 15). Полоса портов —
## 2 клетки у края, как и раньше, поэтому переходы доступны и при воде на самой границе.
const SPAN: int = 17


## Локальный центр острова сектора в аксиальных координатах.
static func local_center_axial(sector: Sector) -> Vector2i:
	return HexGrid.offset_to_axial((sector.width - 1) / 2, (sector.height - 1) / 2)


## Направление из сектора from в соседний to (аксиальная разность их hex_pos), иначе (0,0).
static func direction_between(planet: Planet, from_id: int, to_id: int) -> Vector2i:
	if planet == null or from_id == to_id:
		return Vector2i.ZERO
	var a: Sector = planet.get_sector(from_id)
	var b: Sector = planet.get_sector(to_id)
	if a == null or b == null:
		return Vector2i.ZERO
	var d: Vector2i = b.hex_pos - a.hex_pos
	return d if HexGrid.DIRECTIONS.has(d) else Vector2i.ZERO


## Внутри ли клетка острова сектора.
static func in_island(sector: Sector, cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= sector.width or cell.y >= sector.height:
		return false
	var radius: int = mini(sector.width, sector.height) / 2
	return HexGrid.distance(HexGrid.offset_to_axial(cell.x, cell.y), local_center_axial(sector)) <= radius


## Аксиальное направление шага местной клетки (0..5) или (0,0).
static func step_direction(from_cell: Vector2i, to_cell: Vector2i, sector: Sector) -> Vector2i:
	var d: Vector2i = HexGrid.offset_to_axial(to_cell.x, to_cell.y) - HexGrid.offset_to_axial(from_cell.x, from_cell.y)
	return d if HexGrid.DIRECTIONS.has(d) else Vector2i.ZERO


## Насколько клетка выдвинута наружу в направлении dir (кубическое скалярное произведение).
static func outward_affinity(sector: Sector, cell: Vector2i, dir: Vector2i) -> int:
	var p: Vector2i = HexGrid.offset_to_axial(cell.x, cell.y) - local_center_axial(sector)
	# кубические координаты (x=q, z=r, y=-x-z); аксиальный dir -> cube(d.x, -d.x-d.y, d.y)
	return _cube_dot(p, dir)


static func _cube_dot(p: Vector2i, d: Vector2i) -> int:
	# dot((q, -q-r, r), (dq, -dq-dr, dr))
	return p.x * d.x + (-p.x - p.y) * (-d.x - d.y) + p.y * d.y


## Парная клетка в соседнем секторе при выходе из local_cell в направлении dir.
## (-1,-1) — направление не соседнее, клетка не на границе по этому направлению или
## целевая точка вне сетки/острова.
static func crossing_target(sector: Sector, neighbor: Sector, local_cell: Vector2i, dir: Vector2i) -> Vector2i:
	if sector == null or neighbor == null or not HexGrid.DIRECTIONS.has(dir):
		return Vector2i(-1, -1)
	if not in_island(sector, local_cell) or outward_affinity(sector, local_cell, dir) <= 0:
		return Vector2i(-1, -1)
	var center_a: Vector2i = local_center_axial(sector)
	var rel: Vector2i = HexGrid.offset_to_axial(local_cell.x, local_cell.y) - center_a
	var span: int = SPAN
	var rel_b: Vector2i = rel - Vector2i(dir.x * span, dir.y * span)
	var ax_b: Vector2i = local_center_axial(neighbor) + rel_b
	var off_b: Vector2i = HexGrid.axial_to_offset(ax_b)
	if not in_island(neighbor, off_b):
		return Vector2i(-1, -1)
	return off_b


## Все допустимые порты сектора: [{"dir": axial, "neighbor_id": int, "from": cell, "to": cell}].
static func portals_of(planet: Planet, sector_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sector: Sector = planet.get_sector(sector_id) if planet != null else null
	if sector == null:
		return out
	for nb_id: int in sector.neighbors:
		var neighbor: Sector = planet.get_sector(nb_id)
		var dir: Vector2i = direction_between(planet, sector_id, nb_id)
		if neighbor == null or dir == Vector2i.ZERO:
			continue
		for c: SectorCell in sector.cells:
			var from_cell: Vector2i = Vector2i(c.x, c.y)
			var to_cell: Vector2i = crossing_target(sector, neighbor, from_cell, dir)
			if to_cell.x >= 0:
				out.append({"dir": dir, "neighbor_id": nb_id, "from": from_cell, "to": to_cell})
	return out
