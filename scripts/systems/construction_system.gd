class_name ConstructionSystem
extends SimSystem
## Строительство (этап 2, обновлено на этапе 5): задачи на работу (WorkTask) копят прогресс,
## пока рядом с ними стоят колонисты с приказом ORDER_BUILD.
## Навык стройки — construction (миграция build -> construction, раздел 4.2).
## Работа в секунду = rate_per_level(construction) * уровень * work_speed из Unit.stats()
## (m(S) + предметы) * TechnologyEffects.build_speed_mult владельца задачи (технологии
## «Инструменты» и «Инженерия»). Правило уровня 0: у стройки requires из colony.json build.requires.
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
	# Бонус к скорости стройки от технологий владельца задачи (0 — если владелец не задан).
	var owner_id: int = task.owner
	if owner_id <= 0:
		var owner_colony: Colony = world.get_colony(task.colony_id)
		if owner_colony != null:
			owner_id = owner_colony.owner
	var build_mult: float = TechnologyEffects.build_speed_mult(world, owner_id, _data)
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
		var level: int = u.skill_level("construction")
		var build_cfg: Dictionary = _data.colony_cfg("build", {}) as Dictionary
		var req: Variant = build_cfg.get("requires", null)
		if req is Dictionary and _data.requires_failure(req as Dictionary, level) != "":
			continue
		if level <= 0:
			continue
		var speed_mult: float = float(u.stats(_data).get("work_speed", 1.0))
		var rate: float = _data.skill_rate_per_level("construction") * float(level) * speed_mult * u.trait_build_mult(_data)
		total += rate * dt * build_mult
		u.add_skill_xp("construction", rate * dt, _data)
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
	elif task.kind == WorkTask.UPGRADE_BUILDING:
		# Склад -> Ратуша: тип меняется на месте, id/клетка/владелец сохраняются.
		var ub: Building = task.building
		if ub != null and task.upgrade_to != "":
			var be: Dictionary = _data.building_entry(task.upgrade_to)
			ub.type_id = task.upgrade_to
			ub.worker_slots = maxi(1, int(be.get("worker_slots", 1)))
			ub.storage_slots = maxi(0, int(be.get("storage_slots", 1)))
			ub.recipe_id = String(be.get("default_recipe", ""))
			ub.recipe_progress = 0.0
			ub.exhausted = false
			ub.work_required = task.work_required
			# Многоcелочность: footprint/клетки целевого типа (доп. клетки уже
			# зарезервированы на старте апгрейда; здесь синхронизируем и помечаем).
			var target_size: int = clampi(int(be.get("footprint", 1)), 1, BuildingFootprint.MAX_SIZE)
			var up_sector: Sector = world.get_sector(ub.sector_id)
			var old_cells: Array[Vector2i] = BuildingFootprint.building_cells(ub)
			var new_cells: Array[Vector2i] = BuildingFootprint.cells(ub.cell, target_size, up_sector)
			if up_sector != null:
				for old_pos: Vector2i in old_cells:
					if not new_cells.has(old_pos):
						var oc: SectorCell = up_sector.cell_at_vec(old_pos)
						if oc != null and oc.occupant_id == ub.id:
							oc.occupant_id = 0
							oc.occupant_kind = ""
							oc.entry_blocked = false
				for pos: Vector2i in new_cells:
					var nc: SectorCell = up_sector.cell_at_vec(pos)
					if nc != null:
						nc.occupant_id = ub.id
						nc.occupant_kind = "building"
						nc.entry_blocked = false
			ub.footprint = target_size
			ub.cells = new_cells
		var b2: Building = task.building
		if b2 != null:
			b2.complete = true
			b2.work_done = b2.work_required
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
