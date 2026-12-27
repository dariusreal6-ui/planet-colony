class_name MovementSystem
extends SimSystem
## Движение юнитов по заранее найденному пути. Работает целочисленными клетками:
## юнит занимает клетку (occupant_id) и переходит на следующую только когда она свободна.
##
## Этап 3 (занятость клеток): в клетке стоит не больше одного юнита; порядок обхода —
## по возрастанию id (меньший id получает клетку первым). Если следующая клетка занята,
## юнит ждёт (счётчик Unit.blocked_ticks), а через pathfinding.blocked_ticks тиков
## (data/config.json) пробует обойти: перепрокладка пути к своей цели, а если цель —
## та самая занятая клетка, то ближайшая свободная соседняя клетка.

## Этап 3: исход попытки обойти занятую клетку (см. _try_reroute).
const REROUTE_NONE: int = 0
const REROUTE_DETOUR: int = 1
const REROUTE_ADJACENT: int = 2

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

	var terrain_now: SectorCell = sector.cell_at_vec(u.cell)
	var speed_mult: float = 1.0
	if terrain_now != null:
		speed_mult = clampf(float(_data.terrain_entry(terrain_now.terrain).get("move_cost_mult", 1.0)), 0.1, 1.0)
	u.move_progress += u.speed * speed_mult * dt
	# За один тик юнит может пройти несколько клеток, если скорость велика.
	var guard: int = 0
	var last_from: Vector2i = u.cell
	while u.move_progress >= 1.0 and not u.path.is_empty() and guard < 64:
		guard += 1
		var next: Vector2i = u.path[0]
		var ncell: SectorCell = sector.cell_at_vec(next)
		if ncell == null or not ncell.passable:
			u.clear_orders()
			return
		if not ncell.can_unit_enter(_data.max_units_per_cell()):
			# Клетка занята — ждём, не тратя прогресс (этап 3).
			u.blocked_ticks += 1
			u.move_progress = 1.0
			if u.blocked_ticks >= _data.blocked_ticks():
				# Долго ждём — пробуем обойти: перепрокладка пути или соседняя
				# свободная клетка, если занята сама цель.
				var waited: int = u.blocked_ticks
				u.blocked_ticks = 0
				var outcome: int = _try_reroute(world, sector, u)
				if outcome == REROUTE_DETOUR:
					world.log_decision(u, "move", "клетка (%d;%d) занята — обхожу (ждал %d тик.)" % [next.x, next.y, waited])
				elif outcome == REROUTE_ADJACENT:
					world.log_decision(u, "move", "цель (%d;%d) занята — остаюсь рядом" % [next.x, next.y])
				else:
					# Обхода нет: счётчик уже сброшен — повторим попытку через blocked_ticks тиков
					# (журнал не забивается: одинаковые записи подряд не дублируются).
					world.log_decision(u, "move", "ждёт: клетка (%d;%d) занята, обхода нет" % [next.x, next.y])
			break
		# Освобождаем текущую клетку и занимаем следующую.
		var cur: SectorCell = sector.cell_at_vec(u.cell)
		if cur != null:
			cur.remove_unit(u.id)
		last_from = u.cell
		u.cell = next
		ncell.add_unit(u.id, _data.max_units_per_cell())
		u.path.remove_at(0)
		u.move_progress -= 1.0
		u.blocked_ticks = 0

	if u.path.is_empty() and u.move_progress >= 1.0:
		u.move_progress = 0.0
	# Приказ движения выполнен: либо берём следующий из очереди (Shift+действие),
	# либо юнит свободен (order_kind сбрасывается для приказов движения).
	if u.path.is_empty() and u.is_move_order():
		# Этап E: обычный MOVE, дошедший до края гекса, автоматически пересекает грань
		# через парный порт соседнего сектора. Заполненный порт заставляет ждать.
		if (u.order_kind == Unit.ORDER_MOVE or u.order_kind == Unit.ORDER_TRAVEL) and _try_cross_sector(world, u, last_from, u.cell):
			if u.order_kind == Unit.ORDER_TRAVEL and u.sector_id == u.travel_target_sector and u.travel_target_cell.x >= 0:
				if u.cell == u.travel_target_cell:
					u.order_kind = Unit.ORDER_NONE
					u.order_cell = Vector2i(-1, -1)
					u.travel_target_sector = -1
					u.travel_target_cell = Vector2i(-1, -1)
					u.render_pos = Vector2(u.cell.x, u.cell.y)
					return
				if issue_move(world, u, u.travel_target_cell):
					u.order_cell = u.travel_target_cell
					return
			if u.order_kind == Unit.ORDER_TRAVEL and u.sector_id != u.travel_target_sector:
				var route: Array[int] = _travel_route(world, u, u.sector_id, u.travel_target_sector)
				if route.size() >= 2 and _begin_travel_hop(world, u, route[1]) == "":
					return
			u.order_kind = Unit.ORDER_NONE
			u.order_cell = Vector2i(-1, -1)
			u.travel_target_sector = -1
			u.travel_target_cell = Vector2i(-1, -1)
			u.render_pos = Vector2(u.cell.x, u.cell.y)
			return
		if not _take_queued_order(world, u):
			if u.order_kind == Unit.ORDER_TRAVEL:
				u.travel_target_sector = -1
				u.travel_target_cell = Vector2i(-1, -1)
			u.order_kind = Unit.ORDER_NONE
			u.order_cell = Vector2i(-1, -1)
	# Плавная позиция для отрисовки (ядро её не использует).
	if u.is_moving():
		u.render_pos = Vector2(u.cell.x, u.cell.y).lerp(Vector2(u.next_cell().x, u.next_cell().y), clampf(u.move_progress, 0.0, 1.0))
	else:
		u.render_pos = Vector2(u.cell.x, u.cell.y)


## Этап E: автоматический переход через грань по последнему шагу внутри сектора.
func _try_cross_sector(world: WorldState, u: Unit, from_cell: Vector2i, to_cell: Vector2i) -> bool:
	if world.planet == null or from_cell == to_cell:
		return false
	var old_sector: Sector = world.get_sector(u.sector_id)
	if old_sector == null:
		return false
	var dir: Vector2i = SectorPortals.step_direction(from_cell, to_cell, old_sector)
	if dir == Vector2i.ZERO:
		return false
	var neighbor: Sector = world.planet.sector_at_hex(old_sector.hex_pos + dir)
	if neighbor == null:
		return false
	var target: Vector2i = SectorPortals.crossing_target(old_sector, neighbor, to_cell, dir)
	if target.x < 0:
		return false
	var ncell: SectorCell = neighbor.cell_at_vec(target)
	if ncell == null or not ncell.can_unit_enter(_data.max_units_per_cell()):
		return false
	# v16: лимит 200 юнитов ОДНОГО владельца в секторе назначения — заполненный сектор ждёт.
	if not world.can_owner_enter_sector(u.owner, neighbor.id, _data):
		return false
	old_sector.cell_at_vec(to_cell).remove_unit(u.id)
	world.leave_squad_on_sector_change(u)
	u.sector_id = neighbor.id
	u.cell = target
	u.path.clear()
	u.move_progress = 0.0
	u.blocked_ticks = 0
	ncell.add_unit(u.id, _data.max_units_per_cell())
	world.log_decision(u, "travel", "перешёл в сектор %d через порт (%d;%d)" % [neighbor.id + 1, target.x, target.y])
	return true


## Этап E: кратчайший маршрут по графу соседства секторов (BFS, детерминированный порядок).
func _sector_route(planet: Planet, from_sid: int, to_sid: int) -> Array[int]:
	var out: Array[int] = []
	if planet == null or planet.get_sector(from_sid) == null or planet.get_sector(to_sid) == null:
		return out
	if from_sid == to_sid:
		out.append(from_sid)
		return out
	var prev: Dictionary = {from_sid: -1}
	var queue: Array[int] = [from_sid]
	var head: int = 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		var sec: Sector = planet.get_sector(cur)
		for nb: int in sec.neighbors:
			if prev.has(nb):
				continue
			prev[nb] = cur
			if nb == to_sid:
				var at: int = nb
				while at != -1:
					out.push_front(at)
					at = int(prev[at])
				return out
			queue.append(nb)
	return out


## Этап E: начать многошаговый маршрут. Возвращает "" при успехе или причину отказа.
func start_travel(world: WorldState, u: Unit, target_sector: int, target_cell: Vector2i = Vector2i(-1, -1)) -> String:
	var route: Array[int] = _travel_route(world, u, u.sector_id, target_sector)
	if route.size() < 2:
		return "already here" if route.size() == 1 else "unreachable"
	u.clear_orders()
	u.order_kind = Unit.ORDER_TRAVEL
	u.travel_target_sector = target_sector
	u.travel_target_cell = target_cell
	var err: String = _begin_travel_hop(world, u, route[1])
	if err != "":
		u.clear_orders()
		return err
	return ""


## Этап E: проложить путь к лучшему проходимому порту в сторону next_sector.
func _begin_travel_hop(world: WorldState, u: Unit, next_sector: int) -> String:
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null:
		return "no sector"
	var ports: Array[Dictionary] = SectorPortals.portals_of(world.planet, u.sector_id)
	for port: Dictionary in ports:
		if int(port["neighbor_id"]) != next_sector:
			continue
		var from: Vector2i = port["from"] as Vector2i
		var c: SectorCell = sector.cell_at_vec(from)
		if c == null or not c.passable:
			continue
		var dir: Vector2i = port["dir"] as Vector2i
		# Заходим на порт строго со стороны центра по направлению dir — тогда последний
		# шаг гарантированно наружу и автоматический переход сработает.
		var approach_ax: Vector2i = HexGrid.offset_to_axial(from.x, from.y) - dir
		var approach: Vector2i = HexGrid.axial_to_offset(approach_ax)
		var ac: SectorCell = sector.cell_at_vec(approach)
		if ac == null or not ac.passable or not SectorPortals.in_island(sector, approach):
			continue
		if u.cell != from and issue_move(world, u, approach):
			if u.cell != from and (u.path.is_empty() or u.path[u.path.size() - 1] != from):
				u.path.append(from)
			u.order_cell = from
			if not u.is_moving() and u.order_kind == Unit.ORDER_TRAVEL:
				# Уже стоим на порту: переходим сразу.
				var nb: Sector = world.get_sector(next_sector)
				var target: Vector2i = SectorPortals.crossing_target(sector, nb, from, dir)
				if target.x >= 0 and nb.cell_at_vec(target).can_unit_enter(_data.max_units_per_cell()) \
						and world.can_owner_enter_sector(u.owner, next_sector, _data):
					c.remove_unit(u.id)
					world.leave_squad_on_sector_change(u)
					u.sector_id = next_sector
					u.cell = target
					u.render_pos = Vector2(target.x, target.y)
					nb.cell_at_vec(target).add_unit(u.id, _data.max_units_per_cell())
					if next_sector == u.travel_target_sector:
						if u.travel_target_cell.x >= 0 and u.cell != u.travel_target_cell:
							if issue_move(world, u, u.travel_target_cell):
								u.order_cell = u.travel_target_cell
								return ""
						return ""
					var again: Array[int] = _travel_route(world, u, next_sector, u.travel_target_sector)
					if again.size() >= 2:
						return _begin_travel_hop(world, u, again[1])
			return ""
	return "no reachable port"


## Этап E: маршрут только по проходимым рёбрам. Сектор-сосед доступен, если в текущем
## секторе есть порт в ту сторону с проходимой клеткой выхода и проходимым подходом.
func _travel_route(world: WorldState, u: Unit, from_sid: int, to_sid: int) -> Array[int]:
	var out: Array[int] = []
	if world.planet == null or world.get_sector(from_sid) == null or world.get_sector(to_sid) == null:
		return out
	if from_sid == to_sid:
		out.append(from_sid)
		return out
	var prev: Dictionary = {from_sid: -1}
	var queue: Array[int] = [from_sid]
	var head: int = 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		for nb: int in world.get_sector(cur).neighbors:
			if prev.has(nb) or not _has_passable_port(world, cur, nb, u if cur == from_sid else null):
				continue
			prev[nb] = cur
			if nb == to_sid:
				var at: int = nb
				while at != -1:
					out.push_front(at)
					at = int(prev[at])
				return out
			queue.append(nb)
	return out


func _has_passable_port(world: WorldState, sector_id: int, neighbor_id: int, traveler: Unit = null) -> bool:
	var sector: Sector = world.get_sector(sector_id)
	if sector == null:
		return false
	for port: Dictionary in SectorPortals.portals_of(world.planet, sector_id):
		if int(port["neighbor_id"]) != neighbor_id:
			continue
		var from: Vector2i = port["from"] as Vector2i
		var dir: Vector2i = port["dir"] as Vector2i
		var approach: Vector2i = HexGrid.axial_to_offset(HexGrid.offset_to_axial(from.x, from.y) - dir)
		var fc: SectorCell = sector.cell_at_vec(from)
		var ac: SectorCell = sector.cell_at_vec(approach)
		if fc != null and fc.passable and ac != null and ac.passable and SectorPortals.in_island(sector, approach):
			if traveler != null and traveler.sector_id == sector_id:
				var probe: Dictionary = Pathfinder.find_path_result(sector, traveler.cell, approach, _path_options())
				if not bool(probe.get("found", false)):
					continue
			return true
	return false


## Этап 3: попытка обойти занятую клетку. Возвращает REROUTE_*:
##  REROUTE_NONE       — обхода нет (юнит продолжает ждать);
##  REROUTE_DETOUR     — найден новый путь к своей цели в обход занятой клетки;
##  REROUTE_ADJACENT   — цель и есть занятая клетка, юнит уже рядом: останавливается.
## Если цель (allow_occupied_goal) занята, ищется ближайшая свободная соседняя клетка
## (детерминированный обход 8 соседей, начиная со стороны, с которой идёт юнит).
func _try_reroute(world: WorldState, sector: Sector, u: Unit) -> int:
	if u.path.is_empty():
		return REROUTE_NONE
	var blocked: Vector2i = u.path[0]
	var goal: Vector2i = u.path[u.path.size() - 1]
	# Цель сама занята (allow_occupied_goal): ищем свободную клетку рядом с целью.
	if goal == blocked:
		# Уже стоим рядом с целью — считаем её достигнутой: просто останавливаемся.
		if maxi(absi(u.cell.x - goal.x), absi(u.cell.y - goal.y)) <= 1:
			u.path.clear()
			u.move_progress = 0.0
			return REROUTE_ADJACENT
		var spot: Vector2i = _free_neighbor_of(sector, goal, u.cell)
		if spot.x < 0:
			return REROUTE_NONE
		var res_free: Dictionary = Pathfinder.find_path_result(sector, u.cell, spot, _path_options())
		if not bool(res_free.get("found", false)):
			return REROUTE_NONE
		var free_path: Array[Vector2i] = []
		free_path.assign(res_free.get("path", free_path))
		# order_cell не меняем: приказ (например, добыча) остаётся на прежней цели,
		# а юнит встаёт в свободной клетке рядом с ней (расстояние <= 1).
		u.path = free_path
		u.move_progress = 0.0
		return REROUTE_DETOUR
	# Обычный случай: перепрокладка к цели в обход (занятые клетки — препятствия).
	var opts: Dictionary = _path_options()
	opts["allow_occupied_goal"] = true
	var res: Dictionary = Pathfinder.find_path_result(sector, u.cell, goal, opts)
	if not bool(res.get("found", false)):
		return REROUTE_NONE
	var new_path: Array[Vector2i] = []
	new_path.assign(res.get("path", new_path))
	if not new_path.is_empty() and new_path[0] == blocked:
		return REROUTE_NONE
	u.path = new_path
	u.move_progress = 0.0
	return REROUTE_DETOUR


## Этап 3: свободная проходимая клетка рядом с целью (детерминированный обход 8 соседей,
## начиная со стороны, с которой юнит идёт). (-1,-1) — свободной нет.
func _free_neighbor_of(sector: Sector, goal: Vector2i, from: Vector2i) -> Vector2i:
	var dirs: Array[Vector2i] = []
	var dx: int = signi(goal.x - from.x)
	var dy: int = signi(goal.y - from.y)
	if dx != 0 or dy != 0:
		dirs.append(Vector2i(dx, dy))
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
			Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		if not dirs.has(d):
			dirs.append(d)
	for d: Vector2i in dirs:
		var spot: Vector2i = Vector2i(goal.x + d.x, goal.y + d.y)
		var c: SectorCell = sector.cell_at_vec(spot)
		if c != null and c.can_unit_enter(_data.max_units_per_cell()):
			return spot
	return Vector2i(-1, -1)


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
## v17: приказ, выданный НА СЕРЕДИНЕ шага, не отбрасывает юнита назад: прогресс перехода
## (move_progress) и клетка, в которую он уже идёт, сохраняются; новый маршрут строится
## от следующей клетки, поэтому визуально юнит продолжает движение без рывка к старту.
## Приказ в тот же пункт назначения не пересчитывает путь вовсе.
func issue_move(world: WorldState, unit: Unit, goal: Vector2i) -> bool:
	var sector: Sector = world.get_sector(unit.sector_id)
	if sector == null:
		return false
	var opts: Dictionary = _path_options()
	opts["allow_occupied_goal"] = true
	if unit.is_moving() and unit.move_progress > 0.0:
		var cur_goal: Vector2i = unit.path[unit.path.size() - 1]
		if cur_goal == goal:
			unit.blocked_ticks = 0
			return true  # тот же пункт назначения — путь и прогресс не трогаем
		var next_step: Vector2i = unit.path[0]
		var res_next: Dictionary = Pathfinder.find_path_result(sector, next_step, goal, opts)
		if bool(res_next.get("found", false)):
			var rerouted: Array[Vector2i] = [next_step]
			var tail: Array[Vector2i] = []
			tail.assign(res_next.get("path", tail))
			rerouted.append_array(tail)
			unit.path = rerouted
			unit.blocked_ticks = 0
			return true  # move_progress сохраняется: сначала доходим текущий шаг, затем новый путь
		# Если от следующей клетки маршрут не строится — запасной старый путь от текущей.
	var res: Dictionary = Pathfinder.find_path_result(sector, unit.cell, goal, opts)
	if not bool(res.get("found", false)):
		return false
	var new_path: Array[Vector2i] = []
	new_path.assign(res.get("path", new_path))
	unit.path = new_path
	unit.move_progress = 0.0
	unit.blocked_ticks = 0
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
