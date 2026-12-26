class_name ScheduleSystem
extends SimSystem
## Этап B: поведение колониста по расписанию и приоритетам работ.
##
## Раз в тик для каждого живого колониста:
##  - определяется блок расписания (data/schedule.json) на текущий час и вид дня;
##  - sleep  -> колонист идёт в свою колонию и спит (ORDER_SLEEP);
##  - rest   -> отдыхает в колонии (ORDER_REST);
##  - free   -> свободное время: автоматических заданий нет;
##  - work   -> выбирает доступную работу с НАИБОЛЬШИМ приоритетом (4 > 3 > 2 > 1 > 0-выключено),
##              при равном приоритете — в порядке data/work_priorities.json -> order;
##  - голод (NeedsSystem) важнее расписания: еда прерывает любой приказ и восстанавливает его.
##
## Виды автоматической работы:
##  - mining       -> добыча ближайшего доступного ресурса своего сектора (учёт занятости точки);
##  - construction -> помощь на незавершённых задачах стройки/улучшения/основания своей колонии;
##  - haul / clean -> разовые задания odd_carry / odd_clean из work_priorities.json -> odd_job;
##  - cooking/plants/animals/crafting/research/medicine -> работа у готового здания,
##    чей рецепт требует тот же навык, что и вид работы (plants, crafting, intellectual, ...).
##
## Приказы игрока (auto_order == false) система не заменяет и не снимает. Повторная проверка
## авто-задания каждый тик отпускает работника, если ресурс кончился, склад полон, нет входа
## или задача завершена, после чего он сразу выбирает следующее дело по приоритетам.
## Все изменения детерминированы: обход по возрастанию id, без глобального randf().

var _data: GameData = null
var _movement: MovementSystem = null


func _init(data: GameData, movement: MovementSystem = null) -> void:
	_data = data
	_movement = movement


func system_name() -> String:
	return "schedule"


func tick(world: WorldState, _dt: float) -> void:
	if world == null or world.planet == null or _data == null:
		return
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		if not world.units.has(key):
			continue
		var u: Unit = world.units[key] as Unit
		if u == null or not u.is_colonist() or u.is_dead():
			continue
		_tick_unit(world, u)


## Один колонист за тик. dt не нужен: решение о блоке принимается по целому часу суток.
func _tick_unit(world: WorldState, u: Unit) -> void:
	var hour: int = Unit.hour_of_day(world.tick, _data)
	var day_kind: String = Unit.day_kind_at(world.tick, _data)
	var block: String = u.schedule_block_at(day_kind, hour)
	if block == "":
		return  # у колониста нет расписания — не вмешиваемся
	if u.auto_order:
		if _auto_order_valid(world, u, block):
			return
		# Авто-заказ устарел: режим сменился, ресурс исчерпан, задача выполнена и т.п.
		u.clear_orders()
		world.log_decision(u, "schedule", "по расписанию: %s" % _block_title(block))
	# Ручные приказы, патруль, очередь Shift-приказов и приём пищи неприкосновенны.
	if u.order_kind != Unit.ORDER_NONE or u.is_moving() or not u.patrol_points.is_empty() or not u.order_queue.is_empty():
		return
	if block == Unit.BLOCK_SLEEP:
		_go_to_colony(world, u, Unit.ORDER_SLEEP)
	elif block == Unit.BLOCK_REST:
		_go_to_colony(world, u, Unit.ORDER_REST)
	elif block == Unit.BLOCK_WORK:
		_choose_work(world, u)
	# BLOCK_FREE: свободное время — автоматических задач нет.


# ---------------------------------------------------------------- Проверка актуальности авто-приказа

func _auto_order_valid(world: WorldState, u: Unit, block: String) -> bool:
	match u.order_kind:
		Unit.ORDER_SLEEP:
			return block == Unit.BLOCK_SLEEP and _resting_colony_valid(world, u)
		Unit.ORDER_REST:
			return block == Unit.BLOCK_REST and _resting_colony_valid(world, u)
		Unit.ORDER_GATHER:
			return block == Unit.BLOCK_WORK and _gather_valid(world, u)
		Unit.ORDER_BUILD:
			return block == Unit.BLOCK_WORK and _build_valid(world, u)
		Unit.ORDER_PRODUCE:
			return block == Unit.BLOCK_WORK and _produce_valid(world, u)
		Unit.ORDER_ODD_JOB:
			return block == Unit.BLOCK_WORK and _odd_valid(u)
	return false


## Колония, в которой колонист спит/отдыхает, всё ещё существует и принадлежит ему.
func _resting_colony_valid(world: WorldState, u: Unit) -> bool:
	var colony: Colony = world.get_colony(u.order_task_id)
	return colony != null and colony.owner == u.owner


func _gather_valid(world: WorldState, u: Unit) -> bool:
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null or world.get_colony(u.colony_id) == null:
		return false
	var cell: SectorCell = sector.cell_at_vec(u.order_cell)
	if cell == null or cell.resource == "" or cell.amount <= 0.0:
		return false
	if not world.is_resource_unlocked(cell.resource, _data, u.owner):
		return false
	return _resource_skill_ok(u, cell.resource)


func _build_valid(world: WorldState, u: Unit) -> bool:
	var task: WorkTask = world.get_task(u.order_task_id)
	if task == null or task.is_complete() or task.sector_id != u.sector_id:
		return false
	var colony: Colony = world.get_colony(task.colony_id)
	if colony == null or colony.owner != u.owner:
		return false
	if u.colony_id != 0 and u.colony_id != colony.id:
		return false
	return _construction_skill_ok(u)


func _produce_valid(world: WorldState, u: Unit) -> bool:
	var building: Building = world.get_building(u.order_task_id)
	if building == null or not building.complete or building.sector_id != u.sector_id:
		return false
	var colony: Colony = world.get_colony(building.colony_id)
	if colony == null or colony.owner != u.owner:
		return false
	if u.colony_id != 0 and u.colony_id != colony.id:
		return false
	var rid: String = _recipe_of(building)
	if rid == "":
		return false
	var recipe: Dictionary = _data.recipe_entry(rid)
	if recipe.is_empty():
		return false
	# Рецепт могли сменить командой SET_RECIPE — работник должен подходить к новому рецепту.
	if not _worker_meets_recipe(u, building, recipe):
		return false
	return _building_can_work(world, colony, building, recipe)


func _odd_valid(u: Unit) -> bool:
	var jobs: Dictionary = _data.needs_cfg("odd_jobs")
	var entry: Dictionary = jobs.get(u.order_job, {}) as Dictionary
	if entry.is_empty():
		return false
	var skill: String = String(entry.get("skill", ""))
	if skill == "":
		return false
	return u.skill_level(skill) < int(entry.get("max_level", 1))


# ---------------------------------------------------------------- Сон и отдых

func _go_to_colony(world: WorldState, u: Unit, kind: String) -> void:
	var colony: Colony = _colony_of(world, u)
	var title: String = _block_title(kind)
	if colony == null:
		world.log_decision(u, "schedule", "%s: нет своей колонии" % title)
		return
	u.clear_work_order()
	u.patrol_points.clear()
	u.order_kind = kind
	u.order_task_id = colony.id
	u.order_cell = colony.cell
	u.auto_order = true
	if _chebyshev(u.cell, colony.cell) > 1 and _movement != null:
		_movement.issue_move(world, u, colony.cell)
	world.log_decision(u, "schedule", "по расписанию: %s" % title)


# ---------------------------------------------------------------- Выбор работы по приоритетам

func _choose_work(world: WorldState, u: Unit) -> void:
	var ids: Array[String] = _data.work_type_ids()
	var top: int = _data.work_priority_max()
	var low: int = _data.work_priority_min()
	# Большее число — более важная работа; при равенстве решает порядок в work_priorities.json.
	for level: int in range(top, low - 1, -1):
		for work_type: String in ids:
			if u.priority_of(work_type) != level:
				continue
			var entry: Dictionary = _data.work_type_entry(work_type)
			var req_skill: String = _data.requires_skill(entry)
			if _data.requires_failure(entry, u.skill_level(req_skill)) != "":
				continue
			if _try_start(world, u, work_type, entry):
				world.log_decision(u, "schedule", "по расписанию: %s (приоритет %d)" % [
					String(entry.get("title", work_type)), level])
				return
	world.log_decision(u, "schedule", "рабочее время: нет доступных задач по приоритетам")


func _try_start(world: WorldState, u: Unit, work_type: String, entry: Dictionary) -> bool:
	match work_type:
		"mining":
			return _assign_mining(world, u)
		"construction":
			return _assign_construction(world, u)
		"haul", "clean":
			return _assign_odd(world, u, entry)
		_:
			return _assign_production(world, u, work_type, entry)


## Добыча: ближайшая достижимая точка своего сектора; сначала точки, где меньше работников.
func _assign_mining(world: WorldState, u: Unit) -> bool:
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null or world.get_colony(u.colony_id) == null:
		return false
	var candidates: Array[Dictionary] = []
	for c: SectorCell in sector.cells:
		if c == null or c.resource == "" or c.amount <= 0.0:
			continue
		if not world.is_resource_unlocked(c.resource, _data, u.owner):
			continue
		if not _resource_skill_ok(u, c.resource):
			continue
		var cell_pos: Vector2i = Vector2i(c.x, c.y)
		candidates.append({
			"cell": cell_pos,
			"workers": _gatherers_at(world, u, cell_pos),
			"dist": _chebyshev(u.cell, cell_pos),
		})
	if candidates.is_empty():
		return false
	candidates.sort_custom(_mining_less)
	for cand: Dictionary in candidates:
		var target: Vector2i = cand["cell"] as Vector2i
		u.clear_work_order()
		u.patrol_points.clear()
		u.order_kind = Unit.ORDER_GATHER
		u.order_cell = target
		u.order_task_id = 0
		if _send_near(world, u, target):
			u.auto_order = true
			return true
		u.clear_work_order()
	return false


static func _mining_less(a: Dictionary, b: Dictionary) -> bool:
	var wa: int = int(a.get("workers", 0))
	var wb: int = int(b.get("workers", 0))
	if wa != wb:
		return wa < wb
	var da: int = int(a.get("dist", 0))
	var db: int = int(b.get("dist", 0))
	if da != db:
		return da < db
	var ca: Vector2i = a.get("cell", Vector2i.ZERO) as Vector2i
	var cb: Vector2i = b.get("cell", Vector2i.ZERO) as Vector2i
	if ca.y != cb.y:
		return ca.y < cb.y
	return ca.x < cb.x


func _gatherers_at(world: WorldState, u: Unit, cell_pos: Vector2i) -> int:
	var n: int = 0
	for key: Variant in world.units.keys():
		var other: Unit = world.units[key] as Unit
		if other == null or other.id == u.id:
			continue
		if other.order_kind == Unit.ORDER_GATHER and other.sector_id == u.sector_id and other.order_cell == cell_pos:
			n += 1
	return n


func _resource_skill_ok(u: Unit, res_id: String) -> bool:
	var entry: Dictionary = _data.resource_entry(res_id)
	var skill: String = _data.requires_skill(entry)
	if skill == "":
		skill = "mining"
	return _data.requires_failure(entry, u.skill_level(skill)) == ""


## Стройка: первая по id незавершённая задача своей колонии в своём секторе.
func _assign_construction(world: WorldState, u: Unit) -> bool:
	if not _construction_skill_ok(u):
		return false
	var ids: Array = world.work_tasks.keys()
	ids.sort()
	for key: Variant in ids:
		var task: WorkTask = world.work_tasks[key] as WorkTask
		if task == null or task.is_complete() or task.sector_id != u.sector_id:
			continue
		var colony: Colony = world.get_colony(task.colony_id)
		if colony == null or colony.owner != u.owner:
			continue
		if u.colony_id != 0 and u.colony_id != colony.id:
			continue
		u.clear_work_order()
		u.patrol_points.clear()
		u.order_kind = Unit.ORDER_BUILD
		u.order_task_id = task.id
		u.order_cell = task.cell
		if _send_near(world, u, task.cell):
			u.auto_order = true
			return true
		u.clear_work_order()
	return false


func _construction_skill_ok(u: Unit) -> bool:
	var cfg: Dictionary = _data.colony_cfg("build", {}) as Dictionary
	var req: Dictionary = cfg.get("requires", {}) as Dictionary
	# colony.json хранит requires без обёртки {"requires": ...}, поэтому навык берём напрямую.
	var skill: String = String(req.get("skill", ""))
	return _data.requires_failure({"requires": req}, u.skill_level(skill)) == ""


## Производство: готовое здание своей колонии, чей рецепт требует навык этого вида работы.
func _assign_production(world: WorldState, u: Unit, work_type: String, work_entry: Dictionary) -> bool:
	var want_skill: String = _data.requires_skill(work_entry)
	if want_skill == "":
		return false
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or not b.complete or b.sector_id != u.sector_id:
			continue
		var colony: Colony = world.get_colony(b.colony_id)
		if colony == null or colony.owner != u.owner:
			continue
		if u.colony_id != 0 and u.colony_id != colony.id:
			continue
		var rid: String = _recipe_of(b)
		if rid == "":
			continue
		var recipe: Dictionary = _data.recipe_entry(rid)
		if recipe.is_empty() or _data.requires_skill(recipe) != want_skill:
			continue
		if not _worker_meets_recipe(u, b, recipe):
			continue
		if not _building_can_work(world, colony, b, recipe):
			continue
		u.clear_work_order()
		u.patrol_points.clear()
		u.order_kind = Unit.ORDER_PRODUCE
		u.order_task_id = b.id
		u.order_cell = b.cell
		if _send_near(world, u, b.cell):
			u.auto_order = true
			return true
		u.clear_work_order()
	return false


func _worker_meets_recipe(u: Unit, building: Building, recipe: Dictionary) -> bool:
	var req_skill: String = _data.requires_skill(recipe)
	if _data.requires_failure(recipe, u.skill_level(req_skill)) != "":
		return false
	var wr: Dictionary = _data.building_work_requires(building.type_id)
	if not wr.is_empty():
		var wr_skill: String = String(wr.get("skill", ""))
		if _data.requires_failure({"requires": wr}, u.skill_level(wr_skill)) != "":
			return false
	return true


## Может ли здание реально продвинуть рецепт прямо сейчас (зеркало проверок ProductionSystem).
func _building_can_work(world: WorldState, colony: Colony, building: Building, recipe: Dictionary) -> bool:
	var tech: String = String(recipe.get("requires_tech", ""))
	if tech != "" and not world.has_tech(tech, colony.owner):
		return false
	if building.recipe_progress > 0.0:
		return true  # цикл уже оплачен и идёт
	var output: Dictionary = recipe.get("output", {}) as Dictionary
	var bill: Dictionary = recipe.get("bill", {}) as Dictionary
	var max_stock: float = float(bill.get("max_stock", 0.0))
	if max_stock > 0.0:
		var res_id: String = _first_key(output)
		if res_id != "" and world.player_stock_of(colony.owner, res_id) + 1e-6 >= max_stock:
			return false
	var input: Dictionary = recipe.get("input", {}) as Dictionary
	if not input.is_empty() and not world.player_can_pay(colony.owner, input):
		return false
	return true


func _recipe_of(building: Building) -> String:
	if building.recipe_id != "":
		return building.recipe_id
	return String(_data.building_entry(building.type_id).get("default_recipe", ""))


static func _first_key(d: Dictionary) -> String:
	var keys: Array = d.keys()
	keys.sort()
	if keys.is_empty():
		return ""
	return String(keys[0])


## Разовое задание (обучение навыку): haul -> odd_carry, clean -> odd_clean.
func _assign_odd(world: WorldState, u: Unit, entry: Dictionary) -> bool:
	var job_id: String = String(entry.get("odd_job", ""))
	if job_id == "":
		return false
	var job: Dictionary = (_data.needs_cfg("odd_jobs").get(job_id, {}) as Dictionary)
	if job.is_empty():
		return false
	var skill: String = String(job.get("skill", ""))
	if skill == "" or u.skill_level(skill) >= int(job.get("max_level", 1)):
		return false
	u.clear_work_order()
	u.patrol_points.clear()
	u.order_kind = Unit.ORDER_ODD_JOB
	u.order_job = job_id
	u.order_skill = skill
	u.auto_order = true
	return true


# ---------------------------------------------------------------- Геометрия и принадлежность

## Отправить к клетке или на свободную соседнюю (Чебышёв <= 1). true — путь есть/уже рядом.
func _send_near(world: WorldState, u: Unit, target: Vector2i) -> bool:
	if _chebyshev(u.cell, target) <= 1:
		return true
	if _movement == null:
		return false
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null:
		return false
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var spot: Vector2i = Vector2i(target.x + dx, target.y + dy)
			var c: SectorCell = sector.cell_at_vec(spot)
			if c == null or not c.passable or not c.is_free():
				continue
			if _movement.issue_move(world, u, spot):
				return true
	return _movement.issue_move(world, u, target)


func _colony_of(world: WorldState, u: Unit) -> Colony:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony != null and colony.owner == u.owner:
		return colony
	for c: Colony in world.colonies_of(u.owner):
		if c.sector_id == u.sector_id:
			return c
	return null


func _block_title(block: String) -> String:
	var title: String = _data.schedule_block_title(block)
	return title if title != "" else block


static func _chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))
