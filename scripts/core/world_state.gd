class_name WorldState
extends RefCounted
## Полное состояние мира: планета, тик, юниты, фракции, исследования.
## Не зависит от узлов сцены: логика работает с этим объектом напрямую.

var planet: Planet = null
var rng: DetRng = DetRng.new(1)
var tick: int = 0

## Юниты: id -> Unit.
var units: Dictionary = {}
var next_unit_id: int = 1

## Исследованные технологии: id -> true. На этапе 1 дерево общее, флаг shared в tech_tree.json.
var techs: Dictionary = {}

## Id фракций: 0 — нейтральные, 1..4 — игроки (этап 2+ подключит фракции).
var player_ids: Array[int] = [1]


func get_sector(sector_id: int) -> Sector:
	if planet == null:
		return null
	return planet.get_sector(sector_id)


func has_tech(tech_id: String) -> bool:
	return bool(techs.get(tech_id, false))


func unlock_tech(tech_id: String) -> void:
	techs[tech_id] = true


func spawn_unit(owner: int, sector_id: int, cell: Vector2i, data: GameData = null) -> Unit:
	var u: Unit = Unit.new()
	u.id = next_unit_id
	next_unit_id += 1
	u.owner = owner
	u.sector_id = sector_id
	u.cell = cell
	u.render_pos = Vector2(cell.x, cell.y)
	units[u.id] = u
	var sector: Sector = get_sector(sector_id)
	if sector != null:
		var c: SectorCell = sector.cell_at_vec(cell)
		if c != null and c.is_free():
			c.occupant_id = u.id
			c.occupant_kind = "unit"
	return u


func remove_unit(unit: Unit) -> void:
	if unit == null:
		return
	var sector: Sector = get_sector(unit.sector_id)
	if sector != null:
		var c: SectorCell = sector.cell_at_vec(unit.cell)
		if c != null and c.occupant_id == unit.id:
			c.occupant_id = 0
			c.occupant_kind = ""
	units.erase(unit.id)


func units_of(owner: int) -> Array[Unit]:
	var out: Array[Unit] = []
	for key: Variant in units.keys():
		var u: Unit = units[key]
		if u.owner == owner:
			out.append(u)
	return out


## Доступен ли ресурс для добычи (учитывает requires_tech из resources.json).
func is_resource_unlocked(res_id: String, data: GameData) -> bool:
	var entry: Dictionary = data.resource_entry(res_id)
	var tech: String = String(entry.get("requires_tech", ""))
	if tech == "":
		return true
	return has_tech(tech)


## Короткая подпись состояния планеты (для отладки и консольных тестов).
func describe_planet() -> String:
	var lines: PackedStringArray = PackedStringArray()
	if planet == null:
		return "<нет планеты>"
	lines.append("Planet seed=%d grid=%dx%d sector=%dx%d sectors=%d" % [
		planet.seed_value, planet.columns, planet.rows, planet.width, planet.height, planet.sectors.size()])
	for s: Sector in planet.sectors:
		lines.append("  sector %d (%d,%d) biome=%s threat=%.2f passable=%d capital=%s neighbors=%s" % [
			s.id, s.grid_pos.x, s.grid_pos.y, s.biome, s.threat, s.passable_count(),
			str(s.is_capital), str(s.neighbors)])
	return "\n".join(lines)
