class_name MovementSystem
extends SimSystem
## Движение юнитов по заранее найденному пути. Работает целочисленными клетками:
## юнит занимает клетку (occupant_id) и переходит на следующую только когда она свободна.

var _data: GameData = null


func _init(data: GameData) -> void:
	_data = data


func system_name() -> String:
	return "movement"


func tick(world: WorldState, dt: float) -> void:
	if world.planet == null:
		return
	# Детерминированный порядок обхода: по возрастанию id.
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units[key]
		_step_unit(world, u, dt)


func _step_unit(world: WorldState, u: Unit, dt: float) -> void:
	if not u.is_moving():
		u.render_pos = Vector2(u.cell.x, u.cell.y)
		return
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null:
		u.clear_orders()
		return

	u.move_progress += u.speed * dt
	# За один тик юнит может пройти несколько клеток, если скорость велика.
	var guard: int = 0
	while u.move_progress >= 1.0 and not u.path.is_empty() and guard < 64:
		guard += 1
		var next: Vector2i = u.path[0]
		var ncell: SectorCell = sector.cell_at_vec(next)
		if ncell == null or not ncell.passable:
			u.clear_orders()
			return
		if not ncell.is_free():
			# Клетка занята — ждём, не тратя прогресс.
			u.move_progress = 1.0
			break
		# Освобождаем текущую клетку и занимаем следующую.
		var cur: SectorCell = sector.cell_at_vec(u.cell)
		if cur != null and cur.occupant_id == u.id:
			cur.occupant_id = 0
			cur.occupant_kind = ""
		u.cell = next
		ncell.occupant_id = u.id
		ncell.occupant_kind = "unit"
		u.path.remove_at(0)
		u.move_progress -= 1.0

	if u.path.is_empty() and u.move_progress >= 1.0:
		u.move_progress = 0.0
	# Приказ движения выполнен: либо берём следующий из очереди (Shift+действие),
	# либо юнит свободен (order_kind сбрасывается для приказов движения).
	if u.path.is_empty() and u.is_move_order():
		if not _take_queued_order(world, u):
			u.order_kind = Unit.ORDER_NONE
			u.order_cell = Vector2i(-1, -1)
	# Плавная позиция для отрисовки (ядро её не использует).
	if u.is_moving():
		u.render_pos = Vector2(u.cell.x, u.cell.y).lerp(Vector2(u.next_cell().x, u.next_cell().y), clampf(u.move_progress, 0.0, 1.0))
	else:
		u.render_pos = Vector2(u.cell.x, u.cell.y)


## Взять следующий приказ из очереди юнита (поставлен Shift+действие).
## Возвращает true, если приказ принят.
func _take_queued_order(world: WorldState, u: Unit) -> bool:
	var guard: int = 0
	while not u.order_queue.is_empty() and guard < 16:
		guard += 1
		var next: Dictionary = u.order_queue.pop_front()
		var kind: String = String(next.get("kind", Unit.ORDER_MOVE))
		var cell: Vector2i = Vector2i(int(next.get("x", u.cell.x)), int(next.get("y", u.cell.y)))
		if kind == Unit.ORDER_HOLD:
			u.order_kind = Unit.ORDER_HOLD
			u.order_cell = u.cell
			return true
		if kind == Unit.ORDER_GATHER:
			u.order_kind = Unit.ORDER_GATHER
			u.order_cell = cell
			return true
		var sector: Sector = world.get_sector(u.sector_id)
		if sector == null:
			return false
		if u.cell == cell:
			continue
		u.order_kind = kind
		u.order_cell = cell
		if issue_move(world, u, cell):
			return true
	return false


## Отдать юниту приказ идти в цель. Возвращает true, если путь найден.
func issue_move(world: WorldState, unit: Unit, goal: Vector2i) -> bool:
	var sector: Sector = world.get_sector(unit.sector_id)
	if sector == null:
		return false
	var opts: Dictionary = _path_options()
	opts["allow_occupied_goal"] = true
	var res: Dictionary = Pathfinder.find_path_result(sector, unit.cell, goal, opts)
	if not bool(res.get("found", false)):
		return false
	var new_path: Array[Vector2i] = []
	new_path.assign(res.get("path", new_path))
	unit.path = new_path
	unit.move_progress = 0.0
	return true


func _path_options() -> Dictionary:
	var pf: Dictionary = _data.config.get("pathfinding", {}) as Dictionary
	return {
		"max_climb": int(pf.get("max_climb", 1)),
		"climb_cost_penalty": float(pf.get("climb_cost_penalty", 0.5)),
		"diagonal": bool(pf.get("diagonal", true)),
		"ignore_occupancy": false,
		"allow_occupied_goal": false,
	}
