class_name BuildingFootprint
extends RefCounted
## Детерминированные многоcелочные формы зданий (1..6 гексов) в аксиальных координатах
## вокруг центра. Формы не зависят от случайности; клетки связны.
##  - offsets(size): axial-офсеты вокруг центра (0,0), центр первым;
##  - cells(center,size,sector) / cells_for(...): offset-координаты клеток сектора;
##  - is_valid / placement_reason / move_reason / upgrade_reason — единая валидация
##    для CommandProcessor и UI (preview/призрак).
## Причины отказа: "" (ок), "unknown building", "no sector", "bad cell" (вне сетки/острова/
## непроходима), "cell occupied" (юнит/чужое здание/entry_blocked), "resources on cell"
## (живой ресурс amount>0; для mine центр-руда разрешён), "mine requires ore hex",
## "ore depleted", "out of colony radius" (по центру), "not buildable", "same cell",
## "workers inside" (юнит в любой старой клетке), "not built", "no upgrade",
## "town_hall exists", "upgrade in progress".

const MAX_SIZE: int = 6

const SHAPES: Dictionary = {
	1: [Vector2i(0, 0)],
	2: [Vector2i(0, 0), Vector2i(1, 0)],
	3: [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)],
	4: [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 1)],
	5: [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0)],
	6: [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1)],
}
const ORE_RESOURCES: Array[String] = ["iron", "metal", "coal", "gold"]


## Axial-офсеты формы size (1..6), центр первым. size вне диапазона clamp.
static func offsets(size: int) -> Array[Vector2i]:
	var s: int = clampi(size, 1, MAX_SIZE)
	var src: Array = SHAPES.get(s, SHAPES[1]) as Array
	var out: Array[Vector2i] = []
	for off: Variant in src:
		out.append(off as Vector2i)
	return out


## Клетки footprint в offset-координатах сектора (центр первым). sector может быть null -> [center].
static func cells(center: Vector2i, size: int, sector: Sector) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var s: int = clampi(size, 1, MAX_SIZE)
	if sector == null:
		out.append(center)
		return out
	var c_axial: Vector2i = HexGrid.offset_to_axial(center.x, center.y)
	for off: Vector2i in offsets(s):
		out.append(HexGrid.axial_to_offset(c_axial + off))
	return out


## Alias для UI/3D: клетки footprint по центру/размеру/сектору.
static func cells_for(center: Vector2i, size: int, sector: Sector) -> Array[Vector2i]:
	return cells(center, size, sector)


## Размер footprint из buildings.json (1 по умолчанию/для неизвестных).
static func size_of(data: GameData, type_id: String) -> int:
	var entry: Dictionary = data.building_entry(type_id)
	return clampi(int(entry.get("footprint", 1)), 1, MAX_SIZE)


## Клетка внутри острова-гекса сектора (радиус min(w,h)/2, центр offset((w-1)/2,(h-1)/2)).
static func in_island(sector: Sector, x: int, y: int) -> bool:
	if sector == null:
		return false
	var radius: int = mini(sector.width, sector.height) / 2
	var center: Vector2i = HexGrid.offset_to_axial((sector.width - 1) / 2, (sector.height - 1) / 2)
	return HexGrid.distance(HexGrid.offset_to_axial(x, y), center) <= radius


## Причина, по которой клетка не может быть частью footprint ("" — может).
## ignore_building_id — своё здание (move/upgrade): его клетки считаются свободными.
static func _block_reason(sector: Sector, pos: Vector2i, ignore_building_id: int = 0) -> String:
	var c: SectorCell = sector.cell_at_vec(pos)
	if c == null or not in_island(sector, pos.x, pos.y) or not c.passable:
		return "bad cell"
	if c.entry_blocked:
		return "cell occupied"
	if not c.unit_ids.is_empty():
		return "cell occupied"
	if c.occupant_id != 0 and c.occupant_id != ignore_building_id:
		return "cell occupied"
	if c.occupant_kind != "" and c.occupant_id == 0:
		return "cell occupied"
	return ""


## Живые ресурсы на клетках footprint: для mine центр-руда обязателен, на остальных клетках
## живые жилы (amount>0) запрещены (не теряем ресурсы). Истощённые (amount==0) допустимы.
static func _resources_reason(sector: Sector, cells_list: Array[Vector2i], center: Vector2i, type_id: String, is_center_mine: bool = false) -> String:
	for pos: Vector2i in cells_list:
		var c: SectorCell = sector.cell_at_vec(pos)
		if c == null:
			return "bad cell"
		if pos == center and type_id == "mine":
			if not ORE_RESOURCES.has(c.resource):
				return "mine requires ore hex"
			if c.amount <= 0.0:
				return "ore depleted"
			continue
		if c.resource != "" and c.amount > 0.0:
			return "resources on cell"
	return ""


## Полная проверка размещения здания type_id центром в center (без оплаты/навыков/технологий).
static func placement_reason(world: WorldState, colony: Colony, type_id: String, center: Vector2i, ignore_building_id: int = 0, check_buildable: bool = true) -> String:
	if world == null or colony == null:
		return "no colony"
	var data: GameData = GameData.get_instance()
	var entry: Dictionary = data.building_entry(type_id)
	if entry.is_empty():
		return "unknown building"
	if check_buildable and entry.has("buildable") and not bool(entry.get("buildable", true)):
		return "not buildable"
	var sector: Sector = world.get_sector(colony.sector_id)
	if sector == null:
		return "no sector"
	var size: int = clampi(int(entry.get("footprint", 1)), 1, MAX_SIZE)
	var cs: Array[Vector2i] = cells(center, size, sector)
	# 1) Границы/остров/проходимость/занятость (сначала центр, затем остальные).
	for pos: Vector2i in cs:
		if pos == center:
			var cc: SectorCell = sector.cell_at_vec(pos)
			if cc == null or not in_island(sector, pos.x, pos.y) or not cc.passable:
				return "bad cell"
	if type_id == "mine":
		var c0: SectorCell = sector.cell_at_vec(center)
		if c0 == null or not ORE_RESOURCES.has(c0.resource):
			return "mine requires ore hex"
		if c0.amount <= 0.0:
			return "ore depleted"
	for pos2: Vector2i in cs:
		var reason: String = _block_reason(sector, pos2, ignore_building_id)
		if reason != "":
			return reason
	var radius: int = int(entry.get("radius", 4))
	if maxi(absi(center.x - colony.cell.x), absi(center.y - colony.cell.y)) > radius:
		return "out of colony radius"
	var rreason: String = _resources_reason(sector, cs, center, type_id)
	if rreason != "":
		return rreason
	return ""


static func can_place(world: WorldState, colony: Colony, type_id: String, center: Vector2i) -> bool:
	return placement_reason(world, colony, type_id, center) == ""


## Быстрая проверка: все клетки footprint внутри острова/сетки, проходимы, не entry_blocked,
## без юнитов и чужих зданий (ignore_building_id — своё здание для move/upgrade).
## Живые ресурсы проверяет placement_reason/move_reason/upgrade_reason.
static func is_valid(world: WorldState, sector: Sector, center: Vector2i, size: int, ignore_building_id: int = 0) -> bool:
	if sector == null:
		return false
	var cs: Array[Vector2i] = cells(center, size, sector)
	if cs.is_empty():
		return false
	for pos: Vector2i in cs:
		if _block_reason(sector, pos, ignore_building_id) != "":
			return false
	return true


static func building_cells(b: Building) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if b == null:
		return out
	if not b.cells.is_empty():
		for p: Vector2i in b.cells:
			out.append(p)
	else:
		out.append(b.cell)
	return out


## Проверка переноса готового здания b в new_center. Причина отказа или "".
static func move_reason(world: WorldState, colony: Colony, b: Building, new_center: Vector2i) -> String:
	if world == null or colony == null or b == null:
		return "no building"
	if not b.complete:
		return "not built"
	var sector: Sector = world.get_sector(b.sector_id)
	if sector == null:
		return "no sector"
	var old_center: Vector2i = b.cell
	if new_center == old_center:
		return "same cell"
	var entry: Dictionary = GameData.get_instance().building_entry(b.type_id)
	var radius: int = int(entry.get("radius", 4))
	if maxi(absi(new_center.x - colony.cell.x), absi(new_center.y - colony.cell.y)) > radius:
		return "out of colony radius"
	var old_cells: Array[Vector2i] = building_cells(b)
	# В старых клетках не должно быть юнитов (иначе «перенос с людьми внутри»).
	for pos: Vector2i in old_cells:
		var oc: SectorCell = sector.cell_at_vec(pos)
		if oc != null and not oc.unit_ids.is_empty():
			return "workers inside"
	var size: int = b.footprint if b.footprint > 0 else int(entry.get("footprint", 1))
	var new_cells: Array[Vector2i] = cells(new_center, size, sector)
	for pos2: Vector2i in new_cells:
		var reason: String = _block_reason(sector, pos2, b.id)
		if reason != "":
			return reason
	var rreason: String = _resources_reason(sector, new_cells, new_center, b.type_id)
	if rreason != "":
		return rreason
	return ""


## Проверка апгрейда b -> target_type: цель должна влезть в footprint; старые клетки b
## разрешены (юниты в них допустимы), дополнительные клетки — полностью свободны и без жил.
static func upgrade_reason(world: WorldState, colony: Colony, b: Building, target_type: String = "") -> String:
	if world == null or colony == null or b == null:
		return "no building"
	if not b.complete:
		return "not built"
	var data: GameData = GameData.get_instance()
	var entry: Dictionary = data.building_entry(b.type_id)
	var ttype: String = target_type if target_type != "" else String(entry.get("upgrade_to", ""))
	if ttype == "":
		return "no upgrade"
	var target_entry: Dictionary = data.building_entry(ttype)
	if target_entry.is_empty():
		return "unknown upgrade target"
	if ttype == "town_hall":
		for other: Building in colony.buildings:
			if other != null and other != b and other.type_id == "town_hall":
				return "town_hall exists"
	for key: Variant in world.work_tasks.keys():
		var tw: WorkTask = world.work_tasks[key] as WorkTask
		if tw != null and tw.kind == WorkTask.UPGRADE_BUILDING and tw.building != null \
				and tw.building.colony_id == colony.id and tw.building.type_id == "warehouse":
			return "upgrade in progress"
	var sector: Sector = world.get_sector(b.sector_id)
	if sector == null:
		return "no sector"
	var old_cells: Array[Vector2i] = building_cells(b)
	var size: int = clampi(int(target_entry.get("footprint", 1)), 1, MAX_SIZE)
	var new_cells: Array[Vector2i] = cells(b.cell, size, sector)
	for pos: Vector2i in new_cells:
		if old_cells.has(pos):
			continue  # уже занято этим зданием; юниты внутри допустимы
		var reason: String = _block_reason(sector, pos, b.id)
		if reason != "":
			return reason
		var c: SectorCell = sector.cell_at_vec(pos)
		if c != null and c.resource != "" and c.amount > 0.0:
			return "resources on cell"
	return ""
