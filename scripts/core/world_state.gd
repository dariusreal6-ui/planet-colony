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

## Колонии: id -> Colony.
var colonies: Dictionary = {}
var next_colony_id: int = 1
## Задачи на работу: id -> WorkTask.
var work_tasks: Dictionary = {}
var next_task_id: int = 1
## Постройки: id -> Building (владелец — colony_id в самом здании).
var buildings: Dictionary = {}
var next_building_id: int = 1

## Исследованные технологии: id -> true. На этапе 1 дерево общее, флаг shared в tech_tree.json.
var techs: Dictionary = {}

## Id фракций: 0 — нейтральные, 1..4 — игроки (этап 2+ подключит фракции).
var player_ids: Array[int] = [1]

## Игровые часы (скорость и пауза). ЧАСТЬ СОСТОЯНИЯ МИРА, а не отдельного экрана:
## темп игры общий для всех игроков, поэтому смена скорости — это команда TIME_CONTROL,
## которая меняет этот объект, а симуляция читает его же.
var clock: GameClock = GameClock.new()


## Часы игры (общие для всех игроков).
func time_clock() -> GameClock:
	return clock


func get_sector(sector_id: int) -> Sector:
	if planet == null:
		return null
	return planet.get_sector(sector_id)


func get_colony(colony_id: int) -> Colony:
	return colonies.get(colony_id, null) as Colony


func get_building(building_id: int) -> Building:
	return buildings.get(building_id, null) as Building


func get_task(task_id: int) -> WorkTask:
	return work_tasks.get(task_id, null) as WorkTask


## Колонии фракции в порядке id (детерминированный обход).
func colonies_of(owner: int) -> Array[Colony]:
	var out: Array[Colony] = []
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.owner == owner:
			out.append(c)
	return out


## Колония, которой принадлежит клетка (та же секторная клетка центра колонии).
func colony_at(sector_id: int, cell: Vector2i) -> Colony:
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.sector_id == sector_id and c.cell == cell:
			return c
	return null


## Создать колонию в клетке сектора. Не проверяет валидность места — это делает команда.
func create_colony(owner: int, sector_id: int, cell: Vector2i) -> Colony:
	var c: Colony = Colony.new()
	c.id = next_colony_id
	next_colony_id += 1
	c.owner = owner
	c.sector_id = sector_id
	c.cell = cell
	c.founded_tick = tick
	colonies[c.id] = c
	return c


## Поставить задачу на работу над зданием/стадией/основанием колонии.
## sector_id — где физически идёт работа (для FOUND он задаётся явно).
func add_work_task(kind: String, colony_id: int, cell: Vector2i, work_required: float, building: Building = null, sector_id: int = -1, owner: int = 0) -> WorkTask:
	var task: WorkTask = WorkTask.new()
	task.id = next_task_id
	next_task_id += 1
	task.kind = kind
	task.colony_id = colony_id
	task.cell = cell
	task.work_required = maxf(work_required, 0.0)
	task.building = building
	task.owner = owner
	var colony: Colony = get_colony(colony_id)
	if sector_id >= 0:
		task.sector_id = sector_id
	elif colony != null:
		task.sector_id = colony.sector_id
	elif building != null:
		task.sector_id = building.sector_id
	work_tasks[task.id] = task
	return task


## Создать стройплощадку здания в колонии (без оплаты — оплата в команде).
func add_building(colony: Colony, type_id: String, sector_id: int, cell: Vector2i, work_required: float) -> Building:
	var b: Building = Building.new()
	b.id = next_building_id
	next_building_id += 1
	b.colony_id = colony.id
	b.type_id = type_id
	b.sector_id = sector_id
	b.cell = cell
	b.work_required = maxf(work_required, 0.0)
	b.complete = b.work_required <= 0.0
	buildings[b.id] = b
	colony.buildings.append(b)
	return b


## Убрать все задачи, связанные с колонией/зданием (при отмене или сносе).
func remove_task(task_id: int) -> void:
	work_tasks.erase(task_id)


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


## Спавн колониста: поля из colonists.json (type_id), базовые навыки из skills.json.
func spawn_colonist(owner: int, sector_id: int, cell: Vector2i, data: GameData) -> Unit:
	if data == null:
		return null
	var type_id: String = "settler"
	if data.colonist_entry(type_id).is_empty():
		var ids: Array[String] = data.colonist_ids()
		if ids.is_empty():
			return null
		type_id = ids[0]
	var entry: Dictionary = data.colonist_entry(type_id)
	var u: Unit = spawn_unit(owner, sector_id, cell, data)
	u.type_id = type_id
	u.max_hp = float(entry.get("hp", 60.0))
	u.hp = u.max_hp
	u.speed = float(entry.get("speed", 2.0))
	var start_skills: Dictionary = entry.get("skills", {}) as Dictionary
	for key: Variant in start_skills.keys():
		u.skills[String(key)] = int(start_skills[key])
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
