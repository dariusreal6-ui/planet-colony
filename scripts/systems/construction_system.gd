class_name ConstructionSystem
extends SimSystem
## Строительство (этап 2): задачи на работу (WorkTask) копят прогресс,
## пока рядом с ними стоят колонисты с приказом ORDER_BUILD.
## Навык build ускоряет стройку: работа в секунду = rate_per_level * уровень навыка.
## Когда задача доходит до work_required: здание достраивается (kind == CONSTRUCT)
## или колония поднимается на следующую стадию (kind == UPGRADE).

var _data: GameData = null


func _init(data: GameData) -> void:
	_data = data


func system_name() -> String:
	return "construction"


func tick(world: WorldState, dt: float) -> void:
	if world.work_tasks.is_empty():
		return
	var ids: Array = world.work_tasks.keys()
	ids.sort()
	for key: Variant in ids:
		var task: WorkTask = world.work_tasks[key]
		if task == null:
			continue
		var progress: float = _collect_work(world, task, dt)
		if progress > 0.0:
			task.work_done = minf(task.work_done + progress, task.work_required)
		if task.is_complete():
			_finish_task(world, task)


## Суммарная работа за тик: все работники задачи, стоящие не дальше 1 клетки от неё.
func _collect_work(world: WorldState, task: WorkTask, dt: float) -> float:
	var total: float = 0.0
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units[key]
		if u.order_kind != Unit.ORDER_BUILD or u.order_task_id != task.id:
			continue
		if u.sector_id != _task_sector(world, task):
			continue
		if _chebyshev(u.cell, task.cell) > 1:
			continue
		var level: int = u.skill_level("build")
		if level <= 0:
			continue
		var rate: float = _data.skill_rate_per_level("build") * float(level)
		total += rate * dt
		u.add_skill_xp("build", rate * dt, _data)
	return total


func _task_sector(world: WorldState, task: WorkTask) -> int:
	# У задачи свой сектор: для FOUND он отличается от сектора колонии-заказчика.
	if task.sector_id >= 0:
		return task.sector_id
	var colony: Colony = world.get_colony(task.colony_id)
	if colony != null:
		return colony.sector_id
	if task.building != null:
		return task.building.sector_id
	return -1


func _finish_task(world: WorldState, task: WorkTask) -> void:
	if task.kind == WorkTask.UPGRADE:
		var colony: Colony = world.get_colony(task.colony_id)
		if colony != null:
			colony.stage += 1
	elif task.kind == WorkTask.FOUND:
		_found_colony(world, task)
	else:
		var b: Building = task.building
		if b != null:
			b.complete = true
			b.work_done = b.work_required
	# Работники задачи свободны.
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key]
		if u.order_kind == Unit.ORDER_BUILD and u.order_task_id == task.id:
			u.clear_work_order()
	world.remove_task(task.id)


## Основание новой колонии по завершении задачи FOUND.
## Колония-заказчик тратит население (found.population), новая получает стартовое плодородие.
func _found_colony(world: WorldState, task: WorkTask) -> void:
	var parent: Colony = world.get_colony(task.colony_id)
	if parent == null:
		return
	var found_cfg: Dictionary = _data.colony_cfg("found", {}) as Dictionary
	var pop: int = maxi(1, int(found_cfg.get("population", 1)))
	parent.population = maxi(parent.population - pop, 0)
	var colony: Colony = world.create_colony(parent.owner, task.sector_id, task.cell)
	var fert_cfg: Dictionary = _data.colony_cfg("fertility", {}) as Dictionary
	colony.fertility = float(fert_cfg.get("f_start", 0.5))
	colony.population = pop
	# Колонист-основатель приписывается к новой колонии.
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key]
		if u.is_colonist() and u.colony_id == parent.id and u.sector_id == task.sector_id:
			u.colony_id = colony.id
			break


static func _chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))
