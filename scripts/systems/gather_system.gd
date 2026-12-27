class_name GatherSystem
extends SimSystem
## Добыча ресурсов (этап 2, обновлено на этапе 5):
## - навык добычи — mining (миграция gather -> mining, раздел 4.2);
## - скорость: rate_per_level(mining) * уровень * work_speed из Unit.stats() (это m(S) и предметы);
## - закрытый технологией ресурс (металлы до metallurgy) не добывается — проверка по владельцу;
## - каждая собранная единица добавляет давление добычи H_t колонии (влияет на плодородие).
## - Лесной цикл: дерево больше не зачисляется мгновенно. Лесоруб (ORDER_GATHER по wood)
##   рубит дерево в руки (до carry_capacity = 5), при заполнении идёт к ближайшей готовой
##   лесопилке (ORDER_HAUL с order_task_id == 0 и order_cell = цель) или к центру колонии,
##   выкладывает груз в colony.stock (+ в sawmill.storage), затем возвращается к роще.
##   Истощённая клетка (amount == 0) не восстанавливается: resources.json wood -> finite, p_base 0.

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
		if u.order_kind == Unit.ORDER_CARRY:
			_carry_tick(world, u)
			continue
		if u.order_kind == Unit.ORDER_FORAGE_HAUL:
			_haul_berries(world, u)
			continue
		if u.order_kind == Unit.ORDER_HAUL:
			if u.order_task_id == 0:
				_haul_wood(world, u)
			else:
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
	# Ягоды: сбор в руки до 5 и физическая переноска на ферму/склад (см. _gather_berries).
	if cell.resource == "berries":
		_gather_berries(world, u, dt, cell)
		return
	# Лесной цикл: дерево рубится в руки и переносится физически (см. _chop_wood).
	if cell.resource == "wood":
		_chop_wood(world, u, dt, cell)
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
	var rate: float = _data.skill_rate_per_level(skill) * float(level) * speed_mult \
		* TechnologyEffects.gather_mult(world, u.owner, cell.resource, _data) * u.trait_gather_mult(_data)
	var taken: float = cell.take_resource(rate * dt)
	if taken <= 0.0:
		u.clear_work_order()
		return
	colony.add_stock(cell.resource, taken)
	colony.harvest_pressure += taken
	u.add_skill_xp(skill, taken, _data)
	if cell.amount <= 0.0:
		u.clear_work_order()


# ---------------------------------------------------------------- Ягоды: сбор и переноска

## Сбор ягод: дробный прогресс в chop_progress, целые ягоды — в carry (до 5).
## Навык — plants (resources.json berries.requires), скорость × бонус технологии foraging.
## Куст истощается; пустой куст остаётся на карте и медленно отрастает (p_base 0.2).
func _gather_berries(world: WorldState, u: Unit, dt: float, cell: SectorCell) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null or cell == null or cell.resource != "berries":
		u.clear_work_order()
		return
	if cell.amount <= 0.0:
		if u.carry_amount > 0 and u.carry_type == "berries":
			_start_berry_haul(world, u, colony)
		else:
			u.clear_work_order()
		return
	if u.carry_amount > 0 and u.carry_type != "berries":
		return
	if u.carry_is_full():
		_start_berry_haul(world, u, colony)
		return
	if maxi(absi(u.cell.x - u.order_cell.x), absi(u.cell.y - u.order_cell.y)) > 1:
		return
	var entry: Dictionary = _data.resource_entry("berries")
	var skill: String = _data.requires_skill(entry)
	if skill == "":
		skill = "plants"
	var level: int = u.skill_level(skill)
	var fail: String = _data.requires_failure(entry, level)
	if fail != "":
		world.log_decision(u, "gather", "навык %s %d < %d — сбор ягод недоступен" % [skill, level, _data.requires_level(entry)])
		return
	# Авто-сбор останавливается на gather_target; начатый груз всё равно доносим.
	var target: float = float(entry.get("gather_target", 0.0))
	if target > 0.0 and world.player_stock_of(u.owner, "berries") >= target - 1e-6:
		if u.carry_amount > 0:
			_start_berry_haul(world, u, colony)
		else:
			u.clear_work_order()
		return
	var speed_mult: float = float(u.stats(_data).get("work_speed", 1.0))
	var rate: float = _data.skill_rate_per_level(skill) * float(level) * speed_mult \
		* TechnologyEffects.gather_mult(world, u.owner, "berries", _data) * u.trait_gather_mult(_data)
	u.chop_progress += rate * dt
	var room: int = maxi(0, u.carry_capacity - u.carry_amount)
	var whole: int = int(floor(u.chop_progress + 1e-6))
	if whole > 0 and room > 0:
		var avail: int = int(floor(cell.amount + 1e-6))
		var want: int = mini(whole, room)
		var take_units: int = 0
		var take_frac: float = 0.0
		if avail > 0:
			take_units = mini(want, avail)
			take_frac = float(take_units)
		elif cell.amount > 0.0:
			# Последний неполный остаток куста забираем как одну ягоду: куст доходит до 0.
			take_units = 1
			take_frac = cell.amount
		if take_units > 0:
			cell.take_resource(take_frac)
			var put: int = u.carry_add("berries", take_units)
			if put > 0:
				u.chop_progress = maxf(0.0, u.chop_progress - float(put))
				u.add_skill_xp(skill, float(put), _data)
				colony.harvest_pressure += float(put)
	if cell.amount <= 1e-6:
		cell.amount = 0.0
		u.chop_progress = 0.0
		world.log_decision(u, "gather", "ягодный куст истощён — ищу следующий")
		if u.carry_amount > 0:
			_start_berry_haul(world, u, colony)
		else:
			u.clear_work_order()
		return
	if u.carry_is_full():
		_start_berry_haul(world, u, colony)


## Начать переноску ягод: ближайшая готовая ферма своей колонии в секторе, иначе склад.
func _start_berry_haul(world: WorldState, u: Unit, colony: Colony) -> void:
	var dest: Vector2i = colony.cell
	var farm: Building = _nearest_farm(world, u)
	if farm != null:
		dest = farm.cell
	u.haul_source_cell = u.order_cell
	u.order_kind = Unit.ORDER_FORAGE_HAUL
	u.order_task_id = 0
	u.order_cell = dest
	u.chop_progress = 0.0
	u.patrol_points.clear()
	if _movement != null and maxi(absi(u.cell.x - dest.x), absi(u.cell.y - dest.y)) > 1:
		_movement.issue_move(world, u, dest)
	if farm != null:
		world.log_decision(u, "haul", "несёт %d ягод на ферму №%d" % [u.carry_amount, farm.id])
	else:
		world.log_decision(u, "haul", "несёт %d ягод на склад колонии" % u.carry_amount)


func _nearest_farm(world: WorldState, u: Unit) -> Building:
	var ids: Array = world.buildings.keys()
	ids.sort()
	var best: Building = null
	var best_d: int = 999999
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or b.type_id != "farm" or not b.complete or b.sector_id != u.sector_id:
			continue
		var c: Colony = world.get_colony(b.colony_id)
		if c == null or c.owner != u.owner:
			continue
		if u.colony_id != 0 and u.colony_id != c.id:
			continue
		var d: int = maxi(absi(u.cell.x - b.cell.x), absi(u.cell.y - b.cell.y))
		if d < best_d or (d == best_d and (best == null or b.id < best.id)):
			best = b
			best_d = d
	return best


func _farm_at(world: WorldState, u: Unit, cell: Vector2i) -> Building:
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or b.type_id != "farm" or not b.complete:
			continue
		if b.sector_id != u.sector_id or b.cell != cell:
			continue
		var c: Colony = world.get_colony(b.colony_id)
		if c != null and c.owner == u.owner:
			return b
	return null


## Переноска ягод: дойти до фермы/склада, выложить груз, вернуться к кусту,
## если он ещё не истощён и склад не достиг gather_target.
func _haul_berries(world: WorldState, u: Unit) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null or u.carry_amount <= 0:
		u.clear_orders()
		return
	var dest: Vector2i = u.order_cell
	if dest.x < 0 or dest.y < 0:
		dest = colony.cell
		u.order_cell = dest
	if maxi(absi(u.cell.x - dest.x), absi(u.cell.y - dest.y)) > 1:
		if _movement != null and not u.is_moving():
			if not _movement.issue_move(world, u, dest):
				u.order_cell = colony.cell
				if maxi(absi(u.cell.x - colony.cell.x), absi(u.cell.y - colony.cell.y)) > 1:
					_movement.issue_move(world, u, colony.cell)
		return
	var taken: Dictionary = u.carry_take(999)
	var res_id: String = String(taken.get("type", ""))
	var amount: int = int(taken.get("amount", 0))
	if amount <= 0 or res_id == "":
		u.clear_orders()
		return
	if res_id != "berries":
		u.carry_add(res_id, amount)
		u.clear_orders()
		return
	colony.add_stock(res_id, float(amount))
	var farm: Building = _farm_at(world, u, dest)
	if farm != null:
		farm.storage[res_id] = float(farm.storage.get(res_id, 0.0)) + float(amount)
		world.log_decision(u, "haul", "выложил %d ягод на ферме №%d (склад колонии пополнен)" % [amount, farm.id])
	else:
		world.log_decision(u, "haul", "выложил %d ягод на склад колонии" % amount)
	var src: Vector2i = u.haul_source_cell
	var was_auto: bool = u.auto_order
	var sector: Sector = world.get_sector(u.sector_id)
	var scell: SectorCell = sector.cell_at_vec(src) if sector != null else null
	var target: float = float(_data.resource_entry("berries").get("gather_target", 0.0))
	var still_needed: bool = target <= 0.0 or world.player_stock_of(u.owner, "berries") < target - 1e-6
	u.clear_orders()
	if scell != null and scell.resource == "berries" and scell.amount > 0.0 and still_needed:
		u.order_kind = Unit.ORDER_GATHER
		u.order_cell = src
		u.order_task_id = 0
		u.auto_order = was_auto
		u.haul_source_cell = src
		if _movement != null and maxi(absi(u.cell.x - src.x), absi(u.cell.y - src.y)) > 1:
			if not _movement.issue_move(world, u, src):
				u.clear_work_order()


# ---------------------------------------------------------------- Лесной цикл: рубка и переноска

## Рубка дерева: дробный прогресс копится в Unit.chop_progress, целые единицы уходят в
## u.carry (carry_type = "wood"). При заполнении рук — _start_wood_haul; при истощении
## клетки — приказ завершается (авто-расписание выберет следующую рощу).
func _chop_wood(world: WorldState, u: Unit, dt: float, cell: SectorCell) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null:
		u.clear_work_order()
		return
	if cell == null or cell.resource != "wood" or cell.amount <= 0.0:
		u.clear_work_order()
		return
	# В руках чужой ресурс (не должно случаться в лесном цикле): не рубим, пока не разгрузимся.
	if u.carry_amount > 0 and u.carry_type != "wood":
		return
	# Руки уже полны — не идём к дереву, а сразу несём груз к лесопилке/складу.
	if u.carry_is_full():
		_start_wood_haul(world, u, colony)
		return
	if maxi(absi(u.cell.x - u.order_cell.x), absi(u.cell.y - u.order_cell.y)) > 1:
		return  # ещё идёт к роще
	var entry: Dictionary = _data.resource_entry("wood")
	var skill: String = _data.requires_skill(entry)
	if skill == "":
		skill = "mining"
	var level: int = u.skill_level(skill)
	var fail: String = _data.requires_failure(entry, level)
	if fail != "":
		world.log_decision(u, "gather", "навык %s %d < %d — рубка недоступна" % [skill, level, _data.requires_level(entry)])
		return
	var speed_mult: float = float(u.stats(_data).get("work_speed", 1.0))
	# Технологии: forestry -> +25% к рубке дерева (TechnologyEffects.gather_mult).
	var rate: float = _data.skill_rate_per_level(skill) * float(level) * speed_mult \
		* TechnologyEffects.gather_mult(world, u.owner, "wood", _data) * u.woodcut_mult(_data) * u.trait_gather_mult(_data)
	u.chop_progress += rate * dt
	var room: int = maxi(0, u.carry_capacity - u.carry_amount)
	var whole: int = int(floor(u.chop_progress + 1e-6))
	if whole > 0 and room > 0:
		var avail: int = int(floor(cell.amount + 1e-6))
		var want: int = mini(whole, room)
		var take_units: int = 0
		var take_frac: float = 0.0
		if avail > 0:
			take_units = mini(want, avail)
			take_frac = float(take_units)
		elif cell.amount > 0.0:
			# Последний неполный остаток клетки (< 1) забираем как одно целое дерево,
			# чтобы роща гарантированно доходила до amount == 0 (пень, а не «вечное 0.4»).
			take_units = 1
			take_frac = cell.amount
		if take_units > 0:
			cell.take_resource(take_frac)
			var put: int = u.carry_add("wood", take_units)
			if put > 0:
				u.chop_progress = maxf(0.0, u.chop_progress - float(put))
				u.add_skill_xp(skill, float(put), _data)
				colony.harvest_pressure += float(put)
	if cell.amount <= 1e-6:
		cell.amount = 0.0
		u.chop_progress = 0.0
		world.log_decision(u, "gather", "роща истощена — дерева больше нет (0), ищу следующую")
		if u.carry_amount > 0:
			_start_wood_haul(world, u, colony)
		else:
			u.clear_work_order()
		return
	if u.carry_is_full():
		_start_wood_haul(world, u, colony)


## Начать переноску дерева: цель — ближайшая готовая лесопилка своей колонии в секторе,
## иначе центр колонии. order_task_id == 0 — признак «лесной» переноски (у рудника id >= 1),
## чтобы не занимать слоты работников лесопилки и не путать с _haul_mined.
func _start_wood_haul(world: WorldState, u: Unit, colony: Colony) -> void:
	var dest: Vector2i = colony.cell
	var saw: Building = _nearest_sawmill(world, u)
	if saw != null:
		dest = saw.cell
	u.haul_source_cell = u.order_cell
	u.order_kind = Unit.ORDER_HAUL
	u.order_task_id = 0
	u.order_cell = dest
	u.chop_progress = 0.0
	u.patrol_points.clear()
	# auto_order не меняем: ручной приказ остаётся ручным, авто — автоматическим.
	if _movement != null and maxi(absi(u.cell.x - dest.x), absi(u.cell.y - dest.y)) > 1:
		_movement.issue_move(world, u, dest)
	if saw != null:
		world.log_decision(u, "haul", "несёт %d дерева на лесопилку №%d" % [u.carry_amount, saw.id])
	else:
		world.log_decision(u, "haul", "несёт %d дерева на склад колонии" % u.carry_amount)


## Ближайшая готовая лесопилка своей колонии в своём секторе (при равенстве — меньший id).
func _nearest_sawmill(world: WorldState, u: Unit) -> Building:
	var ids: Array = world.buildings.keys()
	ids.sort()
	var best: Building = null
	var best_d: int = 999999
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or b.type_id != "sawmill" or not b.complete or b.sector_id != u.sector_id:
			continue
		var c: Colony = world.get_colony(b.colony_id)
		if c == null or c.owner != u.owner:
			continue
		if u.colony_id != 0 and u.colony_id != c.id:
			continue
		var d: int = maxi(absi(u.cell.x - b.cell.x), absi(u.cell.y - b.cell.y))
		if d < best_d or (d == best_d and (best == null or b.id < best.id)):
			best = b
			best_d = d
	return best


## Готовая лесопилка в клетке назначения (для учёта груза в b.storage); иначе null.
func _sawmill_at(world: WorldState, u: Unit, cell: Vector2i) -> Building:
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or b.type_id != "sawmill" or not b.complete:
			continue
		if b.sector_id != u.sector_id or b.cell != cell:
			continue
		var c: Colony = world.get_colony(b.colony_id)
		if c != null and c.owner == u.owner:
			return b
	return null


## Переноска дерева (ORDER_HAUL, order_task_id == 0): дойти до order_cell, выложить груз
## в colony.stock (+ tracking в sawmill.storage), вернуться к исходной роще, если она ещё
## не истощена; иначе приказ завершается и авто-расписание выберет следующую рощу.
func _haul_wood(world: WorldState, u: Unit) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null or u.carry_amount <= 0:
		u.clear_orders()
		return
	var dest: Vector2i = u.order_cell
	if dest.x < 0 or dest.y < 0:
		dest = colony.cell
		u.order_cell = dest
	if maxi(absi(u.cell.x - dest.x), absi(u.cell.y - dest.y)) > 1:
		if _movement != null and not u.is_moving():
			if not _movement.issue_move(world, u, dest):
				# Цель недостижима — идём на склад колонии (грузу ничего не грозит).
				u.order_cell = colony.cell
				if maxi(absi(u.cell.x - colony.cell.x), absi(u.cell.y - colony.cell.y)) > 1:
					_movement.issue_move(world, u, colony.cell)
		return
	var taken: Dictionary = u.carry_take(999)
	var res_id: String = String(taken.get("type", "wood"))
	var amount: int = int(taken.get("amount", 0))
	if amount <= 0:
		u.clear_orders()
		return
	colony.add_stock(res_id, float(amount))
	var res_title: String = String(_data.resource_entry(res_id).get("title", res_id))
	var saw: Building = _sawmill_at(world, u, dest)
	if saw != null:
		saw.storage[res_id] = float(saw.storage.get(res_id, 0.0)) + float(amount)
		world.log_decision(u, "haul", "выложил %d %s на лесопилке №%d (склад колонии пополнен)" % [amount, res_title, saw.id])
	else:
		world.log_decision(u, "haul", "выложил %d %s на склад колонии" % [amount, res_title])
	# Вернуться к исходной роще, если в ней ещё есть дерево; иначе — к следующей по расписанию.
	var src: Vector2i = u.haul_source_cell
	var was_auto: bool = u.auto_order
	var sector: Sector = world.get_sector(u.sector_id)
	var scell: SectorCell = sector.cell_at_vec(src) if sector != null else null
	u.clear_orders()
	if scell != null and scell.resource == "wood" and scell.amount > 0.0:
		u.order_kind = Unit.ORDER_GATHER
		u.order_cell = src
		u.order_task_id = 0
		u.auto_order = was_auto
		u.haul_source_cell = src
		if _movement != null and maxi(absi(u.cell.x - src.x), absi(u.cell.y - src.y)) > 1:
			if not _movement.issue_move(world, u, src):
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
	if cell == null or cell.amount <= 0.0 or (cell.resource != "iron" and cell.resource != "metal" and cell.resource != "coal" and cell.resource != "gold"):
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
	var rate: float = _data.skill_rate_per_level("mining") * float(level) * float(u.stats(_data).get("work_speed", 1.0)) \
		* TechnologyEffects.gather_mult(world, u.owner, cell.resource, _data) * u.trait_gather_mult(_data)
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


# ---------------------------------------------------------------- Носильщики склада (ORDER_CARRY)
##
## Физический подвоз: носильщик идёт к ближайшему готовому складу/ратуше, берёт со склада
## колонии до 5 единиц ресурса (order_job), который нужен зданию-получателю (order_cell)
## для следующего цикла рецепта, несёт его и кладёт в Building.storage. ProductionSystem
## при наличии полного входа в storage расходует его, иначе работает со склада колонии.

func _carry_tick(world: WorldState, u: Unit) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null:
		u.clear_orders()
		return
	if u.carry_amount > 0:
		var dest: Vector2i = u.order_cell
		if dest.x < 0 or dest.y < 0:
			_return_carry_to_stock(colony, u)
			u.clear_orders()
			return
		if maxi(absi(u.cell.x - dest.x), absi(u.cell.y - dest.y)) > 1:
			if _movement != null and not u.is_moving():
				_movement.issue_move(world, u, dest)
			return
		var target: Building = _carry_building_at(world, u, dest)
		if target == null:
			# Здание-получатель исчезло — возвращаем груз на склад колонии (не теряем).
			_return_carry_to_stock(colony, u)
			u.clear_orders()
			return
		var rid: String = u.carry_type
		if not target.storage.has(rid) and target.storage.size() >= target.storage_slots:
			# В здании нет места под новый тип груза — возвращаем на склад.
			_return_carry_to_stock(colony, u)
			u.clear_orders()
			return
		var taken: Dictionary = u.carry_take(999)
		var got: int = int(taken.get("amount", 0))
		var res_id: String = String(taken.get("type", rid))
		if got <= 0:
			u.clear_orders()
			return
		target.storage[res_id] = float(target.storage.get(res_id, 0.0)) + float(got)
		world.log_decision(u, "carry", "донёс %d %s до здания №%d (%s)" % [
			got, String(_data.resource_entry(res_id).get("title", res_id)), target.id, target.type_id])
		u.clear_orders()
		return
	# Фаза 1: идём на склад за грузом.
	var wh: Building = _nearest_warehouse(world, u)
	if wh == null:
		u.clear_orders()
		return
	if maxi(absi(u.cell.x - wh.cell.x), absi(u.cell.y - wh.cell.y)) > 1:
		if _movement != null and not u.is_moving():
			_movement.issue_move(world, u, wh.cell)
		return
	var target2: Building = _carry_building_at(world, u, u.order_cell)
	var res_id2: String = u.order_job
	if target2 == null or res_id2 == "":
		u.clear_orders()
		return
	var recipe: Dictionary = _data.recipe_entry(_recipe_id_of(target2))
	if recipe.is_empty():
		u.clear_orders()
		return
	var input: Dictionary = recipe.get("input", {}) as Dictionary
	if not input.has(res_id2):
		u.clear_orders()
		return
	var need: float = float(input[res_id2]) - float(target2.storage.get(res_id2, 0.0))
	var have: float = colony.stock_of(res_id2)
	var take: int = mini(u.carry_capacity, mini(int(floor(need + 1e-6)), int(floor(have + 1e-6))))
	if take <= 0:
		u.clear_orders()
		return
	if not colony.pay({res_id2: float(take)}):
		u.clear_orders()
		return
	var put: int = u.carry_add(res_id2, take)
	if put < take:
		colony.add_stock(res_id2, float(take - put))
	if put <= 0:
		u.clear_orders()
		return
	world.log_decision(u, "carry", "взял на складе %d %s — несёт зданию №%d (%s)" % [
		put, String(_data.resource_entry(res_id2).get("title", res_id2)), target2.id, target2.type_id])
	# Дальше (со следующего тика) carry_amount > 0 — фаза доставки.


func _return_carry_to_stock(colony: Colony, u: Unit) -> void:
	if u.carry_amount <= 0:
		return
	var back: Dictionary = u.carry_take(999)
	var rid: String = String(back.get("type", ""))
	var amount: int = int(back.get("amount", 0))
	if rid != "" and amount > 0:
		colony.add_stock(rid, float(amount))


## Ближайший готовый склад/ратуша своей колонии в своём секторе (при равенстве — меньший id).
func _nearest_warehouse(world: WorldState, u: Unit) -> Building:
	var ids: Array = world.buildings.keys()
	ids.sort()
	var best: Building = null
	var best_d: int = 999999
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or not b.complete or b.sector_id != u.sector_id:
			continue
		if b.type_id != "warehouse" and b.type_id != "town_hall":
			continue
		var c: Colony = world.get_colony(b.colony_id)
		if c == null or c.owner != u.owner:
			continue
		if u.colony_id != 0 and u.colony_id != c.id:
			continue
		var d: int = maxi(absi(u.cell.x - b.cell.x), absi(u.cell.y - b.cell.y))
		if d < best_d or (d == best_d and (best == null or b.id < best.id)):
			best = b
			best_d = d
	return best


## Готовое здание-получатель в клетке (своё, тот же сектор) или null.
func _carry_building_at(world: WorldState, u: Unit, cell: Vector2i) -> Building:
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or not b.complete or b.sector_id != u.sector_id or b.cell != cell:
			continue
		var c: Colony = world.get_colony(b.colony_id)
		if c != null and c.owner == u.owner:
			return b
	return null


func _recipe_id_of(b: Building) -> String:
	if b.recipe_id != "":
		return b.recipe_id
	return String(_data.building_entry(b.type_id).get("default_recipe", ""))
