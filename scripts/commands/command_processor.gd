class_name CommandProcessor
extends RefCounted
## Единый слой обработки команд: валидирует команду и применяет её к состоянию мира.
## Отображение и UI не меняют мир напрямую — только через этот класс.
## На этапе 7 сервер будет вызывать тот же процессор для команд, пришедших по сети.

var world: WorldState = null
var data: GameData = null
var sim: Simulation = null

const QUEUE_LIMIT: int = 512

## Очередь команд, поданных между тиками (исполняются в начале следующего тика).
var _queue: Array[Command] = []

## Результаты последних команд: {"ok": bool, "reason": String, "results": [...]}
var last_result: Dictionary = {}


func _init(p_world: WorldState, p_data: GameData, p_sim: Simulation) -> void:
	world = p_world
	data = p_data
	sim = p_sim


## Поставить команду в очередь (так команды приходят от UI за кадр).
func enqueue(command: Command) -> void:
	if command == null or _queue.size() >= QUEUE_LIMIT:
		return
	_queue.append(command)


## Обработать все команды в очереди. Вызывается один раз перед тиком.
func process_queue() -> void:
	if _queue.is_empty():
		return
	var pending: Array[Command] = _queue
	_queue = []
	for c: Command in pending:
		execute(c)


## Немедленное исполнение команды (валидация + применение).
func execute(command: Command) -> Dictionary:
	last_result = _execute_internal(command)
	return last_result


func _execute_internal(command: Command) -> Dictionary:
	if command == null:
		return {"ok": false, "reason": "null command"}
	var t: String = command.type
	# Команды, которым нужен отряд юнитов, проверяют владение. Стройка/стадия/основание
	# колонии могут прийти без юнитов (работа — задача, работники подключаются отдельно).
	# Управление темпом игры (пауза/скорость) — тоже без юнитов: его может подать любой игрок.
	var needs_units: bool = t != Command.BUILD and t != Command.UPGRADE_COLONY \
		and t != Command.FOUND_COLONY and t != Command.TIME_CONTROL
	if needs_units:
		if not _owns_units(command.player, command.unit_ids):
			return {"ok": false, "reason": "not owner"}
	elif not command.unit_ids.is_empty() and not _owns_units(command.player, command.unit_ids):
		return {"ok": false, "reason": "not owner"}
	# Обычные сравнения вместо match: константы другого класса надёжнее работают как значения.
	if t == Command.MOVE:
		return _do_move(command)
	if t == Command.ATTACK_MOVE:
		return _do_attack_move(command)
	if t == Command.HOLD_POSITION:
		return _do_hold_position(command)
	if t == Command.STOP:
		return _do_stop(command)
	if t == Command.ATTACK:
		return {"ok": false, "reason": "combat is stage 3"}
	if t == Command.PATROL:
		return _do_patrol(command)
	if t == Command.BUILD:
		return _do_build(command)
	if t == Command.GATHER:
		return _do_gather(command)
	if t == Command.RESEARCH:
		return {"ok": false, "reason": "research is stage 5"}
	if t == Command.FOUND_COLONY:
		return _do_found_colony(command)
	if t == Command.UPGRADE_COLONY:
		return _do_upgrade_colony(command)
	if t == Command.TIME_CONTROL:
		return _do_time(command)
	return {"ok": false, "reason": "unknown command: " + t}


# ---------------------------------------------------------------- Этап 3: общий темп игры

## Пауза и скорость x1 / x2 / x4. Меняет ОБЩИЕ часы мира (world.clock), поэтому
## команда от любого игрока действует на всех. Владелец юнитов не проверяется.
func _do_time(command: Command) -> Dictionary:
	var clock: GameClock = world.clock
	if clock == null:
		return {"ok": false, "reason": "no clock"}
	var action: String = String(command.params.get("action", ""))
	if action == Command.TIME_PAUSE:
		clock.set_paused(true)
	elif action == Command.TIME_RESUME:
		clock.set_paused(false)
	elif action == Command.TIME_TOGGLE_PAUSE:
		clock.toggle_pause()
	elif action == Command.TIME_SET_SPEED:
		clock.set_speed(float(command.params.get("speed", 1.0)))
		# Осознанная (кнопкой) смена скорости снимает паузу — как в HOI.
		clock.set_paused(false)
	elif action == Command.TIME_SPEED_UP:
		clock.speed_up()
	elif action == Command.TIME_SPEED_DOWN:
		clock.speed_down()
	else:
		return {"ok": false, "reason": "unknown time action: " + action}
	return {"ok": true, "reason": "", "speed": clock.speed, "paused": clock.paused}


func _owns_units(player: int, unit_ids: Array[int]) -> bool:
	if unit_ids.is_empty():
		return false
	for uid: int in unit_ids:
		if not world.units.has(uid):
			return false
		if (world.units[uid] as Unit).owner != player:
			return false
	return true


## Этап 4: приказ движения. shift = params["append"] — Shift+действие: не заменять
## текущий приказ, а поставить в очередь юнита (см. MovementSystem._take_queued_order).
func _do_move(command: Command) -> Dictionary:
	return _do_move_kind(command, Unit.ORDER_MOVE)


## Атака-марш (A + ЛКМ): юнит идёт в точку и атакует врагов на пути.
## Бой — этап 3, поэтому пока это тот же марш, но с приказом ORDER_ATTACK_MOVE:
## система боя будет выбирать цели только у юнитов с этим приказом.
func _do_attack_move(command: Command) -> Dictionary:
	return _do_move_kind(command, Unit.ORDER_ATTACK_MOVE)


func _do_move_kind(command: Command, order_kind: String) -> Dictionary:
	var append: bool = bool(command.params.get("append", false))
	var moved: int = 0
	var queued: int = 0
	var failed: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		if append and not u.is_idle():
			# Shift: приказ в очередь — выполнится после текущего.
			u.order_queue.append({"kind": order_kind, "x": command.target_cell.x, "y": command.target_cell.y})
			queued += 1
			continue
		# Новый приказ движения отменяет прежнюю работу, патруль и очередь.
		u.clear_work_order()
		u.patrol_points.clear()
		u.patrol_index = 0
		u.order_queue.clear()
		u.order_kind = order_kind
		u.order_cell = command.target_cell
		if sim.movement.issue_move(world, u, command.target_cell):
			moved += 1
		else:
			u.order_kind = Unit.ORDER_NONE
			u.order_cell = Vector2i(-1, -1)
			failed += 1
	if moved == 0 and queued == 0:
		return {"ok": false, "reason": "unreachable", "moved": 0, "failed": failed}
	return {"ok": true, "reason": "", "moved": moved, "queued": queued, "failed": failed}


## H (Hold Position): юнит стоит на месте и не преследует врагов.
func _do_hold_position(command: Command) -> Dictionary:
	var append: bool = bool(command.params.get("append", false))
	var held: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		if append and not u.is_idle():
			u.order_queue.append({"kind": Unit.ORDER_HOLD, "x": u.cell.x, "y": u.cell.y})
			continue
		u.clear_orders()
		u.order_kind = Unit.ORDER_HOLD
		u.order_cell = u.cell
		held += 1
	return {"ok": true, "reason": "", "held": held}


func _do_stop(command: Command) -> Dictionary:
	for uid: int in command.unit_ids:
		(world.units[uid] as Unit).clear_orders()
	return {"ok": true, "reason": "", "stopped": command.unit_ids.size()}


# ---------------------------------------------------------------- Этап 2: добыча и патруль

func _do_gather(command: Command) -> Dictionary:
	var sector_cell: Vector2i = command.target_cell
	var assigned: int = 0
	var failed: int = 0
	var reason: String = ""
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		var err: String = _assign_gather(u, sector_cell)
		if err == "":
			assigned += 1
		else:
			failed += 1
			if reason == "":
				reason = err
	if assigned == 0:
		return {"ok": false, "reason": reason if reason != "" else "cannot gather", "assigned": 0, "failed": failed}
	return {"ok": true, "reason": "", "assigned": assigned, "failed": failed}


## Назначить колонисту добычу в клетке. Возвращает "" при успехе, иначе причину отказа.
func _assign_gather(u: Unit, cell: Vector2i) -> String:
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null:
		return "no sector"
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or c.resource == "":
		return "no resource"
	if not world.is_resource_unlocked(c.resource, data):
		return "resource locked"
	if u.skill_level("gather") <= 0:
		return "no gather skill"
	if world.get_colony(u.colony_id) == null:
		return "no colony"
	var spot_ok: bool = _send_near(u, cell)
	if not spot_ok:
		return "unreachable"
	u.order_kind = Unit.ORDER_GATHER
	u.order_cell = cell
	u.order_task_id = 0
	u.patrol_points.clear()
	return ""


func _do_patrol(command: Command) -> Dictionary:
	var points: Array[Vector2i] = []
	for p: Variant in (command.params.get("points", []) as Array):
		var arr: Array = p as Array
		if arr.size() >= 2:
			points.append(Vector2i(int(arr[0]), int(arr[1])))
	if points.size() < 2:
		return {"ok": false, "reason": "patrol needs 2+ points"}
	var started: int = 0
	var failed: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		u.clear_work_order()
		u.patrol_points = points.duplicate()
		u.patrol_index = -1
		if sim.movement.issue_move(world, u, u.patrol_points[0]):
			u.patrol_index = 0
			started += 1
		else:
			# Первая точка недостижима — пробуем остальные.
			var ok_any: bool = false
			for i: int in range(1, points.size()):
				if sim.movement.issue_move(world, u, points[i]):
					u.patrol_index = i
					ok_any = true
					break
			if ok_any:
				started += 1
			else:
				u.patrol_points.clear()
				failed += 1
	if started == 0:
		return {"ok": false, "reason": "unreachable", "started": 0, "failed": failed}
	return {"ok": true, "reason": "", "started": started, "failed": failed}


## Отправить юнита в клетку или на соседнюю с ней (по Чебышёву <= 1).
## Возвращает false, если дойти нельзя. Если юнит уже рядом — путь не нужен.
func _send_near(u: Unit, target: Vector2i) -> bool:
	if maxi(absi(u.cell.x - target.x), absi(u.cell.y - target.y)) <= 1:
		return true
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
			if sim.movement.issue_move(world, u, spot):
				return true
	return sim.movement.issue_move(world, u, target)


# ---------------------------------------------------------------- Этап 2: колонии и стройка

func _do_build(command: Command) -> Dictionary:
	var colony_id: int = int(command.params.get("colony_id", 0))
	var colony: Colony = world.get_colony(colony_id)
	if colony == null:
		return {"ok": false, "reason": "no colony"}
	if colony.owner != command.player:
		return {"ok": false, "reason": "not owner"}
	var type_id: String = String(command.params.get("type_id", ""))
	var entry: Dictionary = data.building_entry(type_id)
	if entry.is_empty():
		return {"ok": false, "reason": "unknown building"}
	var tech: String = String(entry.get("requires_tech", ""))
	if tech != "" and not world.has_tech(tech):
		return {"ok": false, "reason": "tech required"}
	var cell: Vector2i = command.target_cell
	var sector: Sector = world.get_sector(colony.sector_id)
	if sector == null:
		return {"ok": false, "reason": "no sector"}
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or not c.passable:
		return {"ok": false, "reason": "bad cell"}
	if not c.is_free():
		return {"ok": false, "reason": "cell occupied"}
	var radius: int = int(entry.get("radius", 4))
	if maxi(absi(cell.x - colony.cell.x), absi(cell.y - colony.cell.y)) > radius:
		return {"ok": false, "reason": "out of colony radius"}
	var cost: Dictionary = entry.get("cost", {}) as Dictionary
	if not colony.pay(cost):
		return {"ok": false, "reason": "not enough resources"}
	var building: Building = world.add_building(colony, type_id, colony.sector_id, cell, float(entry.get("work", 0.0)))
	# Стройплощадка занимает клетку: юниты в неё не входят.
	if c.is_free():
		c.occupant_id = building.id
		c.occupant_kind = "building"
	var task: WorkTask = world.add_work_task(WorkTask.CONSTRUCT, colony.id, cell, float(entry.get("work", 0.0)), building, colony.sector_id, command.player)
	var assigned: int = _assign_workers(command.unit_ids, task, cell)
	return {"ok": true, "reason": "", "building_id": building.id, "task_id": task.id, "workers": assigned}


func _do_upgrade_colony(command: Command) -> Dictionary:
	var colony_id: int = int(command.params.get("colony_id", 0))
	var colony: Colony = world.get_colony(colony_id)
	if colony == null:
		return {"ok": false, "reason": "no colony"}
	if colony.owner != command.player:
		return {"ok": false, "reason": "not owner"}
	var next_entry: Dictionary = colony.next_stage_entry(data)
	if next_entry.is_empty():
		return {"ok": false, "reason": "max stage"}
	for key: Variant in world.work_tasks.keys():
		var t: WorkTask = world.work_tasks[key]
		if t.kind == WorkTask.UPGRADE and t.colony_id == colony.id:
			return {"ok": false, "reason": "upgrade in progress"}
	var cost: Dictionary = next_entry.get("cost", {}) as Dictionary
	if not colony.pay(cost):
		return {"ok": false, "reason": "not enough resources"}
	var task: WorkTask = world.add_work_task(WorkTask.UPGRADE, colony.id, colony.cell, float(next_entry.get("work", 0.0)), null, colony.sector_id, command.player)
	var assigned: int = _assign_workers(command.unit_ids, task, colony.cell)
	return {"ok": true, "reason": "", "task_id": task.id, "workers": assigned}


func _do_found_colony(command: Command) -> Dictionary:
	var cell: Vector2i = command.target_cell
	if command.unit_ids.is_empty():
		return {"ok": false, "reason": "no colonist"}
	var founder: Unit = world.units[command.unit_ids[0]]
	if not founder.is_colonist():
		return {"ok": false, "reason": "not a colonist"}
	var sector: Sector = world.get_sector(founder.sector_id)
	if sector == null:
		return {"ok": false, "reason": "no sector"}
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or not c.passable:
		return {"ok": false, "reason": "bad cell"}
	if founder.cell != cell:
		return {"ok": false, "reason": "colonist must stand on the cell"}
	var found_cfg: Dictionary = data.colony_cfg("found", {}) as Dictionary
	var min_dist: int = int(found_cfg.get("min_distance", 4))
	for key: Variant in world.colonies.keys():
		var other: Colony = world.colonies[key]
		if other.sector_id == founder.sector_id:
			if maxi(absi(other.cell.x - cell.x), absi(other.cell.y - cell.y)) < min_dist:
				return {"ok": false, "reason": "too close to another colony"}
	var parent: Colony = world.get_colony(founder.colony_id)
	if parent == null:
		return {"ok": false, "reason": "founder has no colony"}
	if not parent.pay(found_cfg.get("cost", {}) as Dictionary):
		return {"ok": false, "reason": "not enough resources"}
	var task: WorkTask = world.add_work_task(WorkTask.FOUND, parent.id, cell, float(found_cfg.get("work", 0.0)), null, founder.sector_id, command.player)
	var assigned: int = _assign_workers(command.unit_ids, task, cell)
	return {"ok": true, "reason": "", "task_id": task.id, "workers": assigned}


## Подключить перечисленных юнитов к задаче: приказ ORDER_BUILD и путь к месту работы.
func _assign_workers(unit_ids: Array[int], task: WorkTask, work_cell: Vector2i) -> int:
	var assigned: int = 0
	for uid: int in unit_ids:
		if not world.units.has(uid):
			continue
		var u: Unit = world.units[uid]
		if u.sector_id != task.sector_id:
			continue
		if u.skill_level("build") <= 0:
			continue
		u.clear_work_order()
		u.patrol_points.clear()
		u.order_kind = Unit.ORDER_BUILD
		u.order_task_id = task.id
		u.order_cell = work_cell
		_send_near(u, work_cell)
		assigned += 1
	return assigned
