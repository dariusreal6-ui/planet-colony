class_name Pathfinder
extends RefCounted
## Поиск пути по сетке клеток сектора (A* на 4/8 соседях).
## Учитывает: проходимость рельефа, занятость клеток, перепад высот (max_climb),
## стоимость подъёма (climb_cost_penalty). Углы препятствий не срезаются по диагонали.
## Возвращает путь БЕЗ стартовой клетки. Цель == старт => found = true и пустой путь.

const SQRT2: float = 1.4142135623730951


## Полный результат поиска: {"found": bool, "path": Array[Vector2i], "cost": float}.
## options: {"ignore_occupancy": bool, "allow_occupied_goal": bool, "max_climb": int,
##           "climb_cost_penalty": float, "diagonal": bool}
static func find_path_result(sector: Sector, start: Vector2i, goal: Vector2i, options: Dictionary = {}) -> Dictionary:
	var no_path: Array[Vector2i] = []
	var empty: Dictionary = {"found": false, "path": no_path, "cost": 0.0}
	if sector == null:
		return empty
	if not sector.in_bounds(start.x, start.y) or not sector.in_bounds(goal.x, goal.y):
		return empty
	var start_cell: SectorCell = sector.cell_at_vec(start)
	if start_cell == null or not start_cell.passable:
		return empty
	if start == goal:
		var zero_path: Array[Vector2i] = []
		return {"found": true, "path": zero_path, "cost": 0.0}

	var ignore_occupancy: bool = bool(options.get("ignore_occupancy", false))
	var allow_occupied_goal: bool = bool(options.get("allow_occupied_goal", false))
	var max_climb: int = int(options.get("max_climb", 99))
	var climb_penalty: float = float(options.get("climb_cost_penalty", 0.5))
	var diagonal: bool = bool(options.get("diagonal", true))

	var goal_cell: SectorCell = sector.cell_at_vec(goal)
	if goal_cell == null or not goal_cell.passable:
		return empty
	if not ignore_occupancy and not goal_cell.can_unit_enter() and not allow_occupied_goal:
		return empty

	var n: int = sector.cells.size()
	var g_score: PackedFloat32Array = PackedFloat32Array()
	g_score.resize(n)
	g_score.fill(INF)
	var came_from: PackedInt32Array = PackedInt32Array()
	came_from.resize(n)
	came_from.fill(-1)
	var closed: PackedByteArray = PackedByteArray()
	closed.resize(n)
	closed.fill(0)

	var start_idx: int = sector.index(start.x, start.y)
	var goal_idx: int = sector.index(goal.x, goal.y)
	g_score[start_idx] = 0.0

	# Двоичная куча: параллельные массивы индексов и f-оценок.
	var open_idx: Array = []
	var open_f: Array = []
	_heap_push(open_idx, open_f, start_idx, _heuristic(start, goal, diagonal))

	# Сначала 4 ортогональных направления, затем 4 диагональных (если разрешены).
	var directions: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]
	var dir_count: int = 8 if diagonal else 4

	var found: bool = false
	while not open_idx.is_empty():
		var cur_idx: int = _heap_pop(open_idx, open_f)
		if closed[cur_idx] == 1:
			continue
		closed[cur_idx] = 1
		if cur_idx == goal_idx:
			found = true
			break
		var cx: int = cur_idx % sector.width
		var cy: int = cur_idx / sector.width
		var cur_cell: SectorCell = sector.cells[cur_idx]

		var di: int = 0
		while di < dir_count:
			var d: Vector2i = directions[di]
			di += 1
			var nx: int = cx + d.x
			var ny: int = cy + d.y
			if not sector.in_bounds(nx, ny):
				continue
			var nb_idx: int = sector.index(nx, ny)
			var nb: SectorCell = sector.cells[nb_idx]
			if not nb.passable or closed[nb_idx] == 1:
				continue
			var is_diag: bool = d.x != 0 and d.y != 0
			if is_diag:
				# Не срезать углы: обе смежные по осям клетки должны быть проходимы.
				var side_a: SectorCell = sector.cell_at(cx + d.x, cy)
				var side_b: SectorCell = sector.cell_at(cx, cy + d.y)
				if side_a == null or side_b == null or not side_a.passable or not side_b.passable:
					continue
			# Занятость: нельзя входить в занятую клетку (кроме цели, если это разрешено).
			if not ignore_occupancy and not nb.can_unit_enter() and not (allow_occupied_goal and nb_idx == goal_idx):
				continue
			# Перепад высот: подъём/спуск больше max_climb запрещён.
			var climb: int = nb.height - cur_cell.height
			if absi(climb) > max_climb:
				continue

			var step_cost: float = SQRT2 if is_diag else 1.0
			# Подъём дороже, спуск немного дешевле — маршруты идут по склонам, а не по стенам.
			if climb > 0:
				step_cost += climb_penalty * float(climb)
			elif climb < 0:
				step_cost -= climb_penalty * 0.5 * float(-climb)
			step_cost = maxf(step_cost, 0.3)

			var tentative: float = g_score[cur_idx] + step_cost
			if tentative < g_score[nb_idx]:
				g_score[nb_idx] = tentative
				came_from[nb_idx] = cur_idx
				_heap_push(open_idx, open_f, nb_idx, tentative + _heuristic(Vector2i(nx, ny), goal, diagonal))

	if not found:
		return empty

	# Восстановление пути: идём от цели к старту, затем разворачиваем.
	# Цель входит в путь, стартовая клетка — нет (юнит уже стоит на ней).
	var path: Array[Vector2i] = []
	var walk: int = goal_idx
	while walk != -1 and walk != start_idx:
		path.append(Vector2i(walk % sector.width, walk / sector.width))
		walk = came_from[walk]
	path.reverse()
	return {"found": true, "path": path, "cost": g_score[goal_idx]}


## Упрощённая обёртка: только путь (пустой массив, если недостижимо или уже на месте).
static func find_path(sector: Sector, start: Vector2i, goal: Vector2i, options: Dictionary = {}) -> Array[Vector2i]:
	var res: Dictionary = find_path_result(sector, start, goal, options)
	var out: Array[Vector2i] = []
	if not bool(res.get("found", false)):
		return out
	out.assign(res.get("path", out))
	return out


static func _heuristic(a: Vector2i, b: Vector2i, diagonal: bool) -> float:
	var dx: int = absi(a.x - b.x)
	var dy: int = absi(a.y - b.y)
	if diagonal:
		# Октальная эвристика (допустимая для стоимостей 1 и sqrt2).
		return float(maxi(dx, dy)) + (SQRT2 - 1.0) * float(mini(dx, dy))
	return float(dx + dy)


# ---------------------------------------------------------------- Двоичная куча

static func _heap_push(heap_idx: Array, heap_f: Array, idx: int, f: float) -> void:
	heap_idx.append(idx)
	heap_f.append(f)
	var i: int = heap_idx.size() - 1
	while i > 0:
		var parent: int = (i - 1) >> 1
		if float(heap_f[parent]) <= float(heap_f[i]):
			break
		var tmp_i: Variant = heap_idx[parent]
		heap_idx[parent] = heap_idx[i]
		heap_idx[i] = tmp_i
		var tmp_f: Variant = heap_f[parent]
		heap_f[parent] = heap_f[i]
		heap_f[i] = tmp_f
		i = parent


static func _heap_pop(heap_idx: Array, heap_f: Array) -> int:
	var top: int = int(heap_idx[0])
	var last_i: Variant = heap_idx.pop_back()
	var last_f: Variant = heap_f.pop_back()
	var n: int = heap_idx.size()
	if n > 0:
		heap_idx[0] = last_i
		heap_f[0] = last_f
		var i: int = 0
		while true:
			var l: int = 2 * i + 1
			var r: int = 2 * i + 2
			var smallest: int = i
			if l < n and float(heap_f[l]) < float(heap_f[smallest]):
				smallest = l
			if r < n and float(heap_f[r]) < float(heap_f[smallest]):
				smallest = r
			if smallest == i:
				break
			var tmp_i: Variant = heap_idx[smallest]
			heap_idx[smallest] = heap_idx[i]
			heap_idx[i] = tmp_i
			var tmp_f: Variant = heap_f[smallest]
			heap_f[smallest] = heap_f[i]
			heap_f[i] = tmp_f
			i = smallest
	return top
