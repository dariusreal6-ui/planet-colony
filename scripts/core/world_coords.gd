class_name WorldCoords
extends RefCounted
## Этап F: единые мировые координаты для всех секторов-гексов.
## Центр сектора s в глобальном аксиальном пространстве: s.hex_pos * SPAN.
## Локальная клетка переводится в глобальную аксиальную:
##   G = s.hex_pos * SPAN + (offset_to_axial(cell) - local_center_axial(s)).
## SPAN = 15 согласован с SectorPortals: парные клетки порта дают одну и ту же G,
## поэтому колонист при переходе не меняет мировую позицию скачком.

const SPAN: int = SectorPortals.SPAN


## Глобальная аксиальная координата локальной клетки сектора.
static func global_axial(sector: Sector, local_cell: Vector2i) -> Vector2i:
	var center_local: Vector2i = SectorPortals.local_center_axial(sector)
	var rel: Vector2i = HexGrid.offset_to_axial(local_cell.x, local_cell.y) - center_local
	return Vector2i(sector.hex_pos.x * SPAN, sector.hex_pos.y * SPAN) + rel


## Глобальная позиция в пикселях гекс-сетки (для будущего единого 3D/карты).
static func world_pixel(sector: Sector, local_cell: Vector2i, hex_size: float = 1.0) -> Vector2:
	return HexGrid.to_pixel(global_axial(sector, local_cell), hex_size)


## Расстояние в глобальном аксиальном пространстве между клетками любых секторов.
static func axial_distance(planet: Planet, sid_a: int, cell_a: Vector2i, sid_b: int, cell_b: Vector2i) -> int:
	var a: Sector = planet.get_sector(sid_a) if planet != null else null
	var b: Sector = planet.get_sector(sid_b) if planet != null else null
	if a == null or b == null:
		return 999999
	var ga: Vector2i = global_axial(a, cell_a)
	var gb: Vector2i = global_axial(b, cell_b)
	var dq: int = ga.x - gb.x
	var dr: int = ga.y - gb.y
	return (absi(dq) + absi(dr) + absi(dq + dr)) / 2


## Интерполяция мировой позиции между двумя локальными клетками (в аксиальных единицах).
## Используется для плавного перехода без переключения вида.
static func world_lerp(sector: Sector, from_cell: Vector2i, to_cell: Vector2i, t: float) -> Vector2:
	var a: Vector2 = Vector2(global_axial(sector, from_cell))
	var b: Vector2 = Vector2(global_axial(sector, to_cell))
	return a.lerp(b, clampf(t, 0.0, 1.0))


## Обратное преобразование: все локальные клетки, накрывающие глобальную аксиальную точку.
## На линии шва порта возвращается две клетки соседних секторов (общая точка перехода).
static func locals_at(planet: Planet, global_ax: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if planet == null:
		return out
	for s: Sector in planet.sectors:
		var center_local: Vector2i = SectorPortals.local_center_axial(s)
		var rel: Vector2i = global_ax - Vector2i(s.hex_pos.x * SPAN, s.hex_pos.y * SPAN)
		var off: Vector2i = HexGrid.axial_to_offset(center_local + rel)
		if SectorPortals.in_island(s, off):
			out.append({"sector_id": s.id, "cell": off})
	return out
