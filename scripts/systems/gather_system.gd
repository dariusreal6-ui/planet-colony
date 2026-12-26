class_name GatherSystem
extends SimSystem
## Добыча ресурсов (этап 2, обновлено на этапе 5):
## - навык добычи — mining (миграция gather -> mining, раздел 4.2);
## - скорость: rate_per_level(mining) * уровень * work_speed из Unit.stats() (это m(S) и предметы);
## - закрытый технологией ресурс (металлы до metallurgy) не добывается — проверка по владельцу;
## - каждая собранная единица добавляет давление добычи H_t колонии (влияет на плодородие).

var _data: GameData = null
var _movement: MovementSystem = null


func _init(data: GameData, movement: MovementSystem = null) -> void:
	_data = data
	_movement = movement


func system_name() -> String:
	return "gather"


func tick(world: WorldState, dt: float) -> void:
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units[key]
		if u.order_kind == Unit.ORDER_HAUL:
			_haul_mined(world, u)
			continue
		if u.order_kind == Unit.ORDER_MINE:
			_mine_one(world, u, dt)
			continue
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


## Этап R: шахтёр внутри рудника добывает руду в руки (до carry_capacity штук).
## Дробный прогресс копится в Building.recipe_progress; гекс истощается по-настоящему.
func _mine_one(world: WorldState, u: Unit, dt: float) -> void:
	var b: Building = world.get_building(u.order_task_id)
	if b == null or b.type_id != "mine" or not b.complete or b.exhausted:
		u.clear_work_order()
		return
	var sector: Sector = world.get_sector(b.sector_id)
	if sector == null:
		u.clear_work_order()
		return
	var cell: SectorCell = sector.cell_at_vec(b.cell)
	if cell == null or cell.amount <= 0.0 or (cell.resource != "iron" and cell.resource != "metal" and cell.resource != "coal"):
		_exhaust_mine(cell, b, u)
		return
	if u.cell != b.cell:
		return
	if u.carry_is_full() or (u.carry_amount > 0 and u.carry_type != cell.resource):
		if u.carry_is_full():
			_start_mine_haul(world, u, b)
		return
	var level: int = u.skill_level("mining")
	if level <= 0:
		return
	var rate: float = _data.skill_rate_per_level("mining") * float(level) * float(u.stats(_data).get("work_speed", 1.0))
	b.recipe_progress += minf(rate * dt, cell.amount)
	var whole: int = int(floor(b.recipe_progress + 1e-6))
	if whole > 0:
		whole = mini(whole, int(floor(cell.amount + 1e-6)))
	var put: int = u.carry_add(cell.resource, whole)
	if put > 0:
		cell.take_resource(float(put))
		b.recipe_progress = maxf(0.0, b.recipe_progress - float(put))
		u.add_skill_xp("mining", float(put), _data)
	if cell.amount <= 1e-6:
		cell.amount = 0.0
		_exhaust_mine(cell, b, u)
		if u.carry_amount > 0:
			_start_mine_haul(world, u, b)


func _exhaust_mine(cell: SectorCell, b: Building, u: Unit) -> void:
	if cell != null:
		cell.entry_blocked = true
	b.exhausted = true
	b.recipe_progress = 0.0
	u.clear_work_order()


## Этап R: полные руки — идём к складу колонии, сохраняя привязку к руднику.
func _start_mine_haul(world: WorldState, u: Unit, b: Building, movement: MovementSystem = null) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null:
		return
	u.order_kind = Unit.ORDER_HAUL
	u.order_task_id = b.id
	u.order_cell = colony.cell
	u.auto_order = true
	u.patrol_points.clear()
	if movement != null and maxi(absi(u.cell.x - colony.cell.x), absi(u.cell.y - colony.cell.y)) > 1:
		movement.issue_move(world, u, colony.cell)
	world.log_decision(u, "haul", "несёт %d %s на склад колонии" % [u.carry_amount, u.carry_type])


## Этап R: доставка руды на склад и возврат в тот же рудник. Вызывается из GatherSystem.tick;
## движение к складу/обратно планируется через _movement, переданный системой.
func _haul_mined(world: WorldState, u: Unit) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null or u.carry_amount <= 0:
		u.clear_orders()
		return
	if maxi(absi(u.cell.x - colony.cell.x), absi(u.cell.y - colony.cell.y)) > 1:
		if _movement != null and not u.is_moving():
			_movement.issue_move(world, u, colony.cell)
		return
	var res_id: String = u.carry_type
	var taken: Dictionary = u.carry_take(999)
	var amount: int = int(taken.get("amount", 0))
	colony.add_stock(res_id, float(amount))
	world.log_decision(u, "haul", "выложил %d %s на склад" % [amount, res_id])
	var b: Building = world.get_building(u.order_task_id)
	if b == null or not b.complete or b.exhausted:
		u.clear_orders()
		return
	u.order_kind = Unit.ORDER_MINE
	u.order_cell = b.cell
	u.auto_order = true
	if _movement != null:
		_movement.issue_move(world, u, b.cell)
