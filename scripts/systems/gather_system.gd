class_name GatherSystem
extends SimSystem
## Добыча ресурсов (этап 2, обновлено на этапе 5):
## - навык добычи — mining (миграция gather -> mining, раздел 4.2);
## - скорость: rate_per_level(mining) * уровень * work_speed из Unit.stats() (это m(S) и предметы);
## - закрытый технологией ресурс (металлы до metallurgy) не добывается — проверка по владельцу;
## - каждая собранная единица добавляет давление добычи H_t колонии (влияет на плодородие).

var _data: GameData = null


func _init(data: GameData) -> void:
	_data = data


func system_name() -> String:
	return "gather"


func tick(world: WorldState, dt: float) -> void:
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units[key]
		if u.order_kind != Unit.ORDER_GATHER:
			continue
		_gather_one(world, u, dt)


func _gather_one(world: WorldState, u: Unit, dt: float) -> void:
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null:
		u.clear_work_order()
		return
	var cell: SectorCell = sector.cell_at_vec(u.order_cell)
	if cell == null or cell.resource == "":
		u.clear_work_order()
		return
	if not world.is_resource_unlocked(cell.resource, _data, u.owner):
		u.clear_work_order()
		return
	if maxi(absi(u.cell.x - u.order_cell.x), absi(u.cell.y - u.order_cell.y)) > 1:
		return  # ещё идёт к точке
	if cell.amount <= 0.0:
		u.clear_work_order()
		return
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null:
		u.clear_work_order()
		return
	# Правило уровня 0: у ресурса есть requires (mining); нулевой уровень не работает.
	var entry: Dictionary = _data.resource_entry(cell.resource)
	var skill: String = _data.requires_skill(entry)
	if skill == "":
		skill = "mining"
	var level: int = u.skill_level(skill)
	var fail: String = _data.requires_failure(entry, level)
	if fail != "":
		world.log_decision(u, "gather", "навык %s %d < %d — добыча недоступна" % [skill, level, _data.requires_level(entry)])
		return
	var speed_mult: float = float(u.stats(_data).get("work_speed", 1.0))
	var rate: float = _data.skill_rate_per_level(skill) * float(level) * speed_mult
	var taken: float = cell.take_resource(rate * dt)
	if taken <= 0.0:
		u.clear_work_order()
		return
	colony.add_stock(cell.resource, taken)
	colony.harvest_pressure += taken
	u.add_skill_xp(skill, taken, _data)
	if cell.amount <= 0.0:
		u.clear_work_order()
