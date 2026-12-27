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
		# v16: участник боя (включая резерв дуэли) не получает приказов по расписанию,
		# пока идёт бой; после боя расписание снова работает как обычно.
		if u.in_combat:
			continue
		_tick_unit(world, u)


## Один колонист за тик. dt не нужен: решение о блоке принимается по целому часу суток.
func _tick_unit(world: WorldState, u: Unit) -> void:
	var block: String = u.block_at_tick(world.tick, _data)
	if block == "":
		return  # у колониста нет расписания — не вмешиваемся
	if u.auto_order:
		if _auto_order_valid(world, u, block):
			# Этап C: появилась более важная доступная работа (например, заложили мастерскую) —
			# пробуем переназначить. Если попытка не дала строго лучшего варианта, прежний
			# авто-приказ и путь полностью восстанавливаются (см. _maybe_upgrade_auto_work).
			_maybe_upgrade_auto_work(world, u)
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
	var base_ok: bool = false
	match u.order_kind:
		Unit.ORDER_SLEEP:
			base_ok = block == Unit.BLOCK_SLEEP and _resting_colony_valid(world, u)
		Unit.ORDER_REST:
			base_ok = block == Unit.BLOCK_REST and _resting_colony_valid(world, u)
		Unit.ORDER_GATHER:
			base_ok = block == Unit.BLOCK_WORK and _gather_valid(world, u)
		Unit.ORDER_BUILD:
			base_ok = block == Unit.BLOCK_WORK and _build_valid(world, u)
		Unit.ORDER_PRODUCE:
			base_ok = block == Unit.BLOCK_WORK and _produce_valid(world, u)
		Unit.ORDER_ODD_JOB:
			base_ok = block == Unit.BLOCK_WORK and _odd_valid(u)
		Unit.ORDER_MINE:
			base_ok = block == Unit.BLOCK_WORK and _mine_valid(world, u)
		Unit.ORDER_HAUL:
			base_ok = block == Unit.BLOCK_WORK and u.carry_amount > 0
		Unit.ORDER_CARRY:
			base_ok = block == Unit.BLOCK_WORK and _carry_valid(world, u)
		Unit.ORDER_FORAGE_HAUL:
			base_ok = block == Unit.BLOCK_WORK and (u.carry_amount > 0 or u.hunt_hides_pending > 0)
		Unit.ORDER_HUNT:
			# Если заяц только что убит, приказ ещё может быть ORDER_HUNT с грузом в руках:
			# не снимаем его до того, как WildlifeSystem переведёт охотника в ORDER_HUNT_HAUL.
			base_ok = block == Unit.BLOCK_WORK and (u.carry_amount > 0 or u.hunt_hides_pending > 0 or _hunt_valid(world, u))
		Unit.ORDER_HUNT_HAUL:
			base_ok = block == Unit.BLOCK_WORK and (u.carry_amount > 0 or u.hunt_hides_pending > 0)
	if not base_ok:
		return false
	if _is_work_kind(u.order_kind):
		var current: String = _current_work_type(world, u)
		# v18: новый колонист мастера (origin_id != "") при всех нулевых приоритетах
		# получает авто-fallback в рабочий блок — его «выключенные» приоритеты считаются авто.
		var auto_fb: bool = u.origin_id != "" and not u.has_any_priority()
		if current == "" or (u.priority_of(current) <= 0 and not auto_fb):
			return false  # работу выключили или она больше не соответствует приоритету
		# Носильщик: если колонист пока на разовом задании odd_carry, но появился реальный
		# подвоз (склад + цель + свободный слот), освобождаем его — расписание назначит ORDER_CARRY.
		if u.order_kind == Unit.ORDER_ODD_JOB and current == "haul" and not _carrier_target(world, u).is_empty():
			return false
	return true


## Колония, в которой колонист спит/отдыхает, всё ещё существует и принадлежит ему.
func _resting_colony_valid(world: WorldState, u: Unit) -> bool:
	# Сон в прикреплённом доме: order_task_id указывает на Building, а не на колонию.
	if u.order_kind == Unit.ORDER_SLEEP:
		var hb: Building = world.get_building(u.order_task_id)
		if hb != null and hb.type_id == "house" and hb.complete and hb.sector_id == u.sector_id:
			var hc: Colony = world.get_colony(hb.colony_id)
			if hc != null and hc.owner == u.owner:
				return true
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
	if not _resource_skill_ok(u, cell.resource):
		return false
	# Ягоды — отдельная работа «Сбор ягод»: не участвуют в выборе рудных ресурсов.
	# Авто-сбор останавливается на gather_target; уже набранный груз доносится.
	if cell.resource == "berries":
		var btarget: float = float(_data.resource_entry("berries").get("gather_target", 0.0))
		if btarget > 0.0 and world.player_stock_of(u.owner, "berries") >= btarget - 1e-6 and u.carry_amount <= 0:
			return false
		return true
	# Этап C: авто-добыча следует за потребностями склада. Если появился более дефицитный
	# ресурс, работник освобождается и в этом же тике берётся за него. Ручная добыча
	# (auto_order == false) сюда не попадает и идёт к указанной игроком точке.
	var preferred: String = _preferred_gather_resource(world, u, _mining_candidates(world, u))
	if preferred != "" and preferred != cell.resource:
		# Лесной цикл: рубщик не бросает дерево, пока складу ещё нужно дерево (иначе он
		# метался бы между рощей и рудой и терял накопленный прогресс рубки). Как только
		# запас wood достигает gather_target, приказ снимается и выбирается следующий ресурс.
		if cell.resource == "wood":
			var wentry: Dictionary = _data.resource_entry("wood")
			var wtarget: float = float(wentry.get("gather_target", 0.0))
			if wtarget - world.player_stock_of(u.owner, "wood") > 1e-6:
				return true
		return false
	return true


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


func _mine_valid(world: WorldState, u: Unit) -> bool:
	var b: Building = world.get_building(u.order_task_id)
	if b == null or b.type_id != "mine" or not b.complete or b.exhausted:
		return false
	var sector: Sector = world.get_sector(b.sector_id)
	if sector == null:
		return false
	var c: SectorCell = sector.cell_at_vec(b.cell)
	return c != null and c.amount > 0.0 and (c.resource == "iron" or c.resource == "metal" or c.resource == "coal" or c.resource == "gold")


## Авто-охота: технология «Охота», цель жива и в своём секторе.
func _hunt_valid(world: WorldState, u: Unit) -> bool:
	if not _has_hunt_tech(world, u):
		return false
	var animal: Dictionary = world.get_animal(u.order_task_id)
	if animal.is_empty() or int(animal.get("sector_id", -1)) != u.sector_id:
		return false
	return float(animal.get("hp", 0.0)) > 0.0


# ---------------------------------------------------------------- Сон и отдых

func _go_to_colony(world: WorldState, u: Unit, kind: String) -> void:
	if kind == Unit.ORDER_SLEEP:
		var house: Building = _free_house(world, u)
		if house != null:
			u.clear_work_order()
			u.patrol_points.clear()
			u.order_kind = Unit.ORDER_SLEEP
			u.order_task_id = house.id
			u.order_cell = house.cell
			u.auto_order = true
			if u.cell != house.cell and _movement != null:
				_movement.issue_move(world, u, house.cell)
			world.log_decision(u, "schedule", "по расписанию: Сон (дом №%d)" % house.id)
			return
	var colony: Colony = _colony_of(world, u)
	var title: String = _block_title(kind)
	if colony == null:
		world.log_decision(u, "schedule", "%s: нет своей колонии" % title)
		return
	u.clear_work_order()
	u.patrol_points.clear()
	u.order_kind = kind
	u.order_task_id = colony.id
	# v18: без свободного дома спим/отдыхаем не все в colony.cell, а на стабильном месте
	# в кольце 1–2 вокруг колонии (по id, без дублей среди спящих) и с обычной скоростью.
	var spot: Vector2i = colony.cell
	if kind == Unit.ORDER_SLEEP or kind == Unit.ORDER_REST:
		spot = _sleep_spot(world, u, colony)
	u.order_cell = spot
	u.auto_order = true
	if u.cell != spot and _movement != null:
		if not (spot == colony.cell and _chebyshev(u.cell, colony.cell) <= 1):
			_movement.issue_move(world, u, spot)
	world.log_decision(u, "schedule", "по расписанию: %s" % title)


## v18: стабильное место сна/отдыха без дома — кольца 1–2 вокруг colony.cell.
## Детерминированно по id; уже занятые спящими места не выбираются (если есть свободные).
## Возвращает colony.cell, только если вокруг нет проходимых клеток.
func _sleep_spot(world: WorldState, u: Unit, colony: Colony) -> Vector2i:
	var sector: Sector = world.get_sector(colony.sector_id)
	if sector == null:
		return colony.cell
	var claimed: Dictionary = {}
	for uk: Variant in world.units.keys():
		var other: Unit = world.units[uk] as Unit
		if other != null and other.id != u.id and other.order_kind == Unit.ORDER_SLEEP \
				and other.auto_order and other.order_task_id == colony.id and other.order_cell != colony.cell:
			claimed[other.order_cell] = true
	var candidates: Array[Vector2i] = []
	var limit: int = world.max_units_per_cell(_data)
	for r: int in [1, 2]:
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var pos: Vector2i = colony.cell + Vector2i(dx, dy)
				var c: SectorCell = sector.cell_at_vec(pos)
				if c == null or not c.passable or c.entry_blocked:
					continue
				if c.occupant_kind == "building":
					continue
				if c.unit_ids.size() >= limit:
					continue
				candidates.append(pos)
	if candidates.is_empty():
		return colony.cell
	var start: int = posmod(u.id, candidates.size())
	for k: int in range(candidates.size()):
		var p: Vector2i = candidates[(start + k) % candidates.size()]
		if not claimed.has(p):
			return p
	return candidates[start]


## Свой готовый дом в секторе со свободным местом (вместимость housing из buildings.json).
## Предпочтение — ближайший по клеткам, при равенстве — меньший id.
func _free_house(world: WorldState, u: Unit) -> Building:
	var housing: int = int((_data.building_entry("house").get("provides", {}) as Dictionary).get("housing", 4))
	if housing <= 0:
		return null
	var best: Building = null
	var best_d: int = 999999
	for key: Variant in world.buildings.keys():
		var b: Building = world.buildings[key] as Building
		if b == null or b.type_id != "house" or not b.complete or b.sector_id != u.sector_id:
			continue
		var c: Colony = world.get_colony(b.colony_id)
		if c == null or c.owner != u.owner:
			continue
		var used: int = 0
		for uk: Variant in world.units.keys():
			var other: Unit = world.units[uk] as Unit
			if other != null and other.id != u.id and other.order_kind == Unit.ORDER_SLEEP and other.order_task_id == b.id:
				used += 1
		if used >= housing:
			continue
		var d: int = maxi(absi(u.cell.x - b.cell.x), absi(u.cell.y - b.cell.y))
		if d < best_d or (d == best_d and (best == null or b.id < best.id)):
			best = b
			best_d = d
	return best


# ---------------------------------------------------------------- Выбор работы по приоритетам

func _choose_work(world: WorldState, u: Unit) -> void:
	var chosen: String = _assign_best_work(world, u)
	if chosen != "":
		_log_assignment(world, u, chosen)
		return
	# Не спамим журнал решений каждый тик, если работы по приоритетам нет (иначе
	# вытесняются важные записи, напр. travel/порты). Пишем только при смене состояния.
	var no_work_msg: String = "рабочее время: нет доступных задач по приоритетам"
	if world.decision_log.last_for_unit(u.id) != no_work_msg:
		world.log_decision(u, "schedule", no_work_msg)


## Назначить самую важную доступную работу. Возвращает id вида работы ("" — ничего не нашлось).
func _assign_best_work(world: WorldState, u: Unit) -> String:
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
				return work_type
	# v18: новые колонисты мастера (origin_id != "") без приоритетов не стоят в рабочий блок:
	# авто-fallback на первую доступную работу по порядку work_priorities (приоритеты Unit
	# не меняются; игрок в любой момент может задать свои). Старые/обычные юниты — как раньше.
	if not u.has_any_priority() and u.origin_id != "":
		for work_type2: String in ids:
			var entry2: Dictionary = _data.work_type_entry(work_type2)
			var req_skill2: String = _data.requires_skill(entry2)
			if _data.requires_failure(entry2, u.skill_level(req_skill2)) != "":
				continue
			if _try_start(world, u, work_type2, entry2):
				return work_type2
	return ""


func _log_assignment(world: WorldState, u: Unit, work_type: String) -> void:
	var entry: Dictionary = _data.work_type_entry(work_type)
	world.log_decision(u, "schedule", "по расписанию: %s (приоритет %d)" % [
		String(entry.get("title", work_type)), u.priority_of(work_type)])


func _try_start(world: WorldState, u: Unit, work_type: String, entry: Dictionary) -> bool:
	match work_type:
		"mining":
			return _assign_mining(world, u)
		"construction":
			return _assign_construction(world, u)
		"foraging":
			return _assign_foraging(world, u)
		"hunting":
			return _assign_hunting(world, u)
		"haul":
			# Сначала физический подвоз на склад/в здания (если есть готовый склад/ратуша),
			# иначе — прежнее разовое задание odd_carry.
			if _assign_carrier(world, u):
				return true
			return _assign_odd(world, u, entry)
		"clean":
			return _assign_odd(world, u, entry)
		_:
			return _assign_production(world, u, work_type, entry)


## Добыча: ближайшая достижимая точка своего сектора; сначала точки, где меньше работников.
func _assign_mining(world: WorldState, u: Unit) -> bool:
	var mine_b: Building = _operational_mine(world, u)
	if mine_b != null:
		u.clear_orders()
		u.order_kind = Unit.ORDER_MINE
		u.order_task_id = mine_b.id
		u.order_cell = mine_b.cell
		if _movement != null and _movement.issue_move(world, u, mine_b.cell):
			u.auto_order = true
			return true
		u.clear_orders()
	var candidates: Array[Dictionary] = _mining_candidates(world, u)
	if candidates.is_empty():
		return false
	# Сначала — самый дефицитный доступный ресурс; при отсутствии дефицита сохраняем
	# прежнее поведение (ближайшая точка с учётом занятости).
	var preferred: String = _preferred_gather_resource(world, u, candidates)
	if preferred != "":
		var preferred_candidates: Array[Dictionary] = []
		for cand: Dictionary in candidates:
			if String(cand.get("resource", "")) == preferred:
				preferred_candidates.append(cand)
		if not preferred_candidates.is_empty():
			candidates = preferred_candidates
	candidates.sort_custom(_mining_less)
	for cand: Dictionary in candidates:
		var target: Vector2i = cand["cell"] as Vector2i
		# Полный сброс прежнего авто-маршрута: иначе при переходе с добычи на стройку
		# колонист продолжал бы идти к старой точке, хотя уже получил новый приказ.
		u.clear_orders()
		u.order_kind = Unit.ORDER_GATHER
		u.order_cell = target
		u.order_task_id = 0
		if _send_near(world, u, target):
			u.auto_order = true
			return true
		u.clear_orders()
	return false


## Готовый неисчерпанный рудник своей колонии в своём секторе (первый по id).
func _operational_mine(world: WorldState, u: Unit) -> Building:
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or b.type_id != "mine" or not b.complete or b.exhausted or b.sector_id != u.sector_id:
			continue
		if _assigned_workers(world, b) >= b.worker_slots:
			continue
		var colony: Colony = world.get_colony(b.colony_id)
		if colony == null or colony.owner != u.owner:
			continue
		if u.colony_id != 0 and u.colony_id != colony.id:
			continue
		var c: SectorCell = world.get_sector(b.sector_id).cell_at_vec(b.cell)
		if c != null and c.amount > 0.0 and (c.resource == "iron" or c.resource == "metal" or c.resource == "coal" or c.resource == "gold"):
			return b
	return null


## Кандидаты на автоматическую добычу без изменения мира и без поиска пути.
func _mining_candidates(world: WorldState, u: Unit) -> Array[Dictionary]:
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null or world.get_colony(u.colony_id) == null:
		return []
	var candidates: Array[Dictionary] = []
	for c: SectorCell in sector.cells:
		if c == null or c.resource == "" or c.amount <= 0.0:
			continue
		if c.resource == "berries":
			continue  # ягоды — работа «Сбор ягод», а не добыча руды/дерева
		if c.resource == "gold":
			# Золото — валюта, а не обычный расходник: авто-назначение не должно
			# приносить его «само»; игрок добывает золото явным ПКМ-приказом или рудником.
			continue
		if not world.is_resource_unlocked(c.resource, _data, u.owner):
			continue
		if not _resource_skill_ok(u, c.resource):
			continue
		var cell_pos: Vector2i = Vector2i(c.x, c.y)
		candidates.append({
			"cell": cell_pos,
			"resource": c.resource,
			"workers": _gatherers_at(world, u, cell_pos),
			"dist": _chebyshev(u.cell, cell_pos),
		})
	return candidates


## Кандидаты на авто-сбор ягод (только чтение): кусты с запасом в своём секторе.
func _foraging_candidates(world: WorldState, u: Unit) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null or world.get_colony(u.colony_id) == null:
		return out
	var entry: Dictionary = _data.resource_entry("berries")
	var target: float = float(entry.get("gather_target", 0.0))
	if target > 0.0 and world.player_stock_of(u.owner, "berries") >= target - 1e-6:
		return out
	if not _resource_skill_ok(u, "berries") or not world.is_resource_unlocked("berries", _data, u.owner):
		return out
	for c: SectorCell in sector.cells:
		if c == null or c.resource != "berries" or c.amount <= 0.0:
			continue
		var cell_pos: Vector2i = Vector2i(c.x, c.y)
		out.append({
			"cell": cell_pos, "resource": "berries",
			"workers": _gatherers_at(world, u, cell_pos),
			"dist": _chebyshev(u.cell, cell_pos),
		})
	return out


func _assign_foraging(world: WorldState, u: Unit) -> bool:
	# Сначала доносим уже набранные ягоды/добычу, потом берём новый куст.
	if u.carry_amount > 0 or u.hunt_hides_pending > 0:
		return false
	var candidates: Array[Dictionary] = _foraging_candidates(world, u)
	if candidates.is_empty():
		return false
	candidates.sort_custom(_mining_less)
	for cand: Dictionary in candidates:
		var target: Vector2i = cand["cell"] as Vector2i
		u.clear_orders()
		u.order_kind = Unit.ORDER_GATHER
		u.order_cell = target
		u.order_task_id = 0
		if _send_near(world, u, target):
			u.auto_order = true
			return true
		u.clear_orders()
	return false


## Кандидаты в цель охоты: живые зайцы своего сектора, ещё не занятые другим охотником.
func _hunt_candidates(world: WorldState, u: Unit) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null or world.get_colony(u.colony_id) == null:
		return out
	if not _has_hunt_tech(world, u) or not _hunting_needed(world, u):
		return out
	var work_entry: Dictionary = _data.work_type_entry("hunting")
	var fail: String = _data.requires_failure(work_entry, u.skill_level(_data.requires_skill(work_entry)))
	if fail != "":
		return out
	var claimed: Dictionary = {}
	var uids: Array = world.units.keys()
	uids.sort()
	for key: Variant in uids:
		var other: Unit = world.units[key] as Unit
		if other == null or other.id == u.id or other.sector_id != u.sector_id:
			continue
		if other.order_kind == Unit.ORDER_HUNT:
			claimed[other.order_task_id] = true
	var aids: Array = world.animals.keys()
	aids.sort()
	for key2: Variant in aids:
		var a: Dictionary = world.animals[key2] as Dictionary
		if int(a.get("sector_id", -1)) != u.sector_id or float(a.get("hp", 0.0)) <= 0.0:
			continue
		if claimed.has(int(a.get("id", 0))):
			continue
		var ac: Vector2i = a.get("cell", Vector2i(-1, -1)) as Vector2i
		out.append({
			"id": int(a.get("id", 0)), "cell": ac,
			"dist": _chebyshev(u.cell, ac),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da: int = int(a.get("dist", 0))
		var db: int = int(b.get("dist", 0))
		if da != db:
			return da < db
		return int(a.get("id", 0)) < int(b.get("id", 0)))
	return out


func _assign_hunting(world: WorldState, u: Unit) -> bool:
	if u.carry_amount > 0 or u.hunt_hides_pending > 0:
		return false
	var candidates: Array[Dictionary] = _hunt_candidates(world, u)
	if candidates.is_empty():
		return false
	for cand: Dictionary in candidates:
		var target: Vector2i = cand["cell"] as Vector2i
		u.clear_orders()
		u.order_kind = Unit.ORDER_HUNT
		u.order_task_id = int(cand.get("id", 0))
		u.order_cell = target
		if _send_near(world, u, target):
			u.auto_order = true
			return true
		u.clear_orders()
	return false


func _has_hunt_tech(world: WorldState, u: Unit) -> bool:
	if _data.tech_entry("hunting").is_empty():
		return true
	return world.has_tech("hunting", u.owner)


## Останавливаем авто-охоту, когда мяса и шкур на складе уже достаточно.
func _hunting_needed(world: WorldState, u: Unit) -> bool:
	var cfg: Dictionary = _data.wildlife.get("hunt", {}) as Dictionary
	var meat_target: float = float(cfg.get("stock_target_meat", 0.0))
	var hides_target: float = float(cfg.get("stock_target_hides", 0.0))
	if meat_target > 0.0 and world.player_stock_of(u.owner, "meat") < meat_target - 1e-6:
		return true
	if hides_target > 0.0 and world.player_stock_of(u.owner, "hides") < hides_target - 1e-6:
		return true
	return meat_target <= 0.0 and hides_target <= 0.0


## Этап C: какой из доступных в секторе ресурсов выгоднее добывать автоматически.
## Смотрим на данные resources.json -> gather_target / gather_stickiness и суммарный склад игрока:
##  - дефицит = gather_target - запас; ресурсы с достатком не предлагаются;
##  - текущая цель получает бонус stickiness, чтобы работник не метался между ресурсами;
##  - если ни один из доступных ресурсов не ниже цели, возвращаем "" (обычная ближайшая точка).
func _preferred_gather_resource(world: WorldState, u: Unit, candidates: Array[Dictionary]) -> String:
	if candidates.is_empty():
		return ""
	var available: Array[String] = []
	for cand: Dictionary in candidates:
		var rid: String = String(cand.get("resource", ""))
		if rid != "" and not available.has(rid):
			available.append(rid)
	var current_res: String = ""
	if u.order_kind == Unit.ORDER_GATHER and u.auto_order:
		var sector: Sector = world.get_sector(u.sector_id)
		if sector != null:
			var cur_cell: SectorCell = sector.cell_at_vec(u.order_cell)
			if cur_cell != null:
				current_res = cur_cell.resource
	var best: String = ""
	var best_score: float = 0.0
	for rid2: String in _data.resource_ids():
		if not available.has(rid2):
			continue
		if rid2 == "gold":
			continue
		var entry: Dictionary = _data.resource_entry(rid2)
		var target: float = float(entry.get("gather_target", 0.0))
		if target <= 0.0:
			continue
		var deficit: float = target - world.player_stock_of(u.owner, rid2)
		if deficit <= 0.0:
			continue
		var score: float = deficit
		if rid2 == current_res:
			score += maxf(float(entry.get("gather_stickiness", 0.0)), 0.0)
		if best == "" or score > best_score + 1e-9:
			best = rid2
			best_score = score
	return best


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
	var task: WorkTask = _first_construction_candidate(world, u)
	if task == null:
		return false
	u.clear_orders()
	u.order_kind = Unit.ORDER_BUILD
	u.order_task_id = task.id
	u.order_cell = task.cell
	if _send_near(world, u, task.cell):
		u.auto_order = true
		return true
	u.clear_orders()
	return false


## Первая по id подходящая задача стройки (только чтение).
func _first_construction_candidate(world: WorldState, u: Unit) -> WorkTask:
	if not _construction_skill_ok(u):
		return null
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
		return task
	return null


func _construction_skill_ok(u: Unit) -> bool:
	var cfg: Dictionary = _data.colony_cfg("build", {}) as Dictionary
	var req: Dictionary = cfg.get("requires", {}) as Dictionary
	# colony.json хранит requires без обёртки {"requires": ...}, поэтому навык берём напрямую.
	var skill: String = String(req.get("skill", ""))
	return _data.requires_failure({"requires": req}, u.skill_level(skill)) == ""


## Производство: готовое здание своей колонии, чей рецепт требует навык этого вида работы.
func _assign_production(world: WorldState, u: Unit, work_type: String, work_entry: Dictionary) -> bool:
	var b: Building = _production_candidate(world, u, work_type, work_entry)
	if b == null:
		return false
	u.clear_orders()
	u.order_kind = Unit.ORDER_PRODUCE
	u.order_task_id = b.id
	u.order_cell = b.cell
	if _send_near(world, u, b.cell):
		u.auto_order = true
		return true
	u.clear_orders()
	return false


## Готовое здание, где этот колонист может работать по виду работы (только чтение).
func _production_candidate(world: WorldState, u: Unit, work_type: String, work_entry: Dictionary) -> Building:
	var want_skill: String = _data.requires_skill(work_entry)
	if want_skill == "":
		return null
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or not b.complete or b.sector_id != u.sector_id:
			continue
		if _assigned_workers(world, b) >= b.worker_slots:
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
		return b
	return null


## Этап R: сколько колонистов уже назначено на здание (лимит worker_slots из данных).
func _assigned_workers(world: WorldState, b: Building) -> int:
	var n: int = 0
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u == null or u.order_task_id != b.id:
			continue
		if u.order_kind == Unit.ORDER_MINE or u.order_kind == Unit.ORDER_HAUL or u.order_kind == Unit.ORDER_PRODUCE:
			n += 1
	return n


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


# ---------------------------------------------------------------- Носильщики склада (haul)

## Склад/ратуша колонии, к которому приписан носильщик (ближайший готовый, при равенстве — меньший id).
func _warehouse_of(world: WorldState, u: Unit) -> Building:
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
		var d: int = _chebyshev(u.cell, b.cell)
		if d < best_d or (d == best_d and (best == null or b.id < best.id)):
			best = b
			best_d = d
	return best


func _building_at_cell(world: WorldState, u: Unit, cell: Vector2i) -> Building:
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


func _carrier_slots_used(world: WorldState, colony_id: int, exclude_unit_id: int = 0) -> int:
	var n: int = 0
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u == null or u.id == exclude_unit_id or not u.is_colonist():
			continue
		if u.order_kind == Unit.ORDER_CARRY and u.colony_id == colony_id:
			n += 1
	return n


## Работники, реально назначенные на здание и стоящие вплотную (как в ProductionSystem).
func _production_workers_present(world: WorldState, b: Building) -> bool:
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u == null or u.order_kind != Unit.ORDER_PRODUCE or u.order_task_id != b.id:
			continue
		if u.sector_id != b.sector_id:
			continue
		if _chebyshev(u.cell, b.cell) <= 1:
			return true
	return false


## Кому и какой ресурс везти: готовое своё здание в секторе с рецептом, у которого есть
## работники, вход не покрыт storage, а ресурс есть на складе колонии. {} — нечего везти.
func _carrier_target(world: WorldState, u: Unit) -> Dictionary:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null:
		return {}
	if _warehouse_of(world, u) == null:
		return {}
	if _carrier_slots_used(world, colony.id, u.id) >= colony.carrier_slots_total():
		return {}
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or not b.complete or b.sector_id != u.sector_id:
			continue
		var bc: Colony = world.get_colony(b.colony_id)
		if bc == null or bc.owner != u.owner:
			continue
		if u.colony_id != 0 and u.colony_id != bc.id:
			continue
		var rid: String = _recipe_of(b)
		if rid == "":
			continue
		var recipe: Dictionary = _data.recipe_entry(rid)
		if recipe.is_empty():
			continue
		var tech: String = String(recipe.get("requires_tech", ""))
		if tech != "" and not world.has_tech(tech, bc.owner):
			continue
		var input: Dictionary = recipe.get("input", {}) as Dictionary
		if input.is_empty():
			continue
		if not _production_workers_present(world, b):
			continue
		var keys: Array = input.keys()
		keys.sort()
		for rk: Variant in keys:
			var needed: String = String(rk)
			var want: float = float(input[rk]) - float(b.storage.get(needed, 0.0))
			if want <= 1e-6:
				continue
			if world.player_stock_of(u.owner, needed) < 1.0 - 1e-6:
				continue
			if not b.storage.has(needed) and b.storage.size() >= b.storage_slots:
				continue
			return {"building": b, "resource": needed}
	return {}


## Назначить колониста носильщиком: идёт к складу за ресурсом order_job, затем несёт
## его в order_cell (здание-получатель). order_task_id = 0 — не занимает слоты зданий.
func _assign_carrier(world: WorldState, u: Unit) -> bool:
	var tgt: Dictionary = _carrier_target(world, u)
	if tgt.is_empty():
		return false
	var wh: Building = _warehouse_of(world, u)
	if wh == null:
		return false
	var b: Building = tgt["building"] as Building
	var rid: String = String(tgt["resource"])
	u.clear_orders()
	u.order_kind = Unit.ORDER_CARRY
	u.order_task_id = 0
	u.order_cell = b.cell
	u.order_job = rid
	if _chebyshev(u.cell, wh.cell) <= 1:
		u.auto_order = true
		return true
	if _send_near(world, u, wh.cell):
		u.auto_order = true
		return true
	u.clear_orders()
	return false


## Актуален ли авто-приказ носильщика: склад ещё есть; при грузе в руках — есть получатель,
## без груза — есть цель и ресурс (иначе GatherSystem снимет приказ, расписание выберет заново).
func _carry_valid(world: WorldState, u: Unit) -> bool:
	if world.get_colony(u.colony_id) == null or _warehouse_of(world, u) == null:
		return false
	var b: Building = _building_at_cell(world, u, u.order_cell)
	if b == null:
		return false
	if u.carry_amount > 0:
		return true
	return u.order_job != ""


## Разовое задание (обучение навыку): haul -> odd_carry, clean -> odd_clean.
func _assign_odd(world: WorldState, u: Unit, entry: Dictionary) -> bool:
	if not _odd_available(u, entry):
		return false
	var job_id: String = String(entry.get("odd_job", ""))
	var job: Dictionary = (_data.needs_cfg("odd_jobs").get(job_id, {}) as Dictionary)
	var skill: String = String(job.get("skill", ""))
	u.clear_orders()
	u.order_kind = Unit.ORDER_ODD_JOB
	u.order_job = job_id
	u.order_skill = skill
	u.auto_order = true
	return true


## Доступно ли разовое задание этого вида работы (только чтение).
func _odd_available(u: Unit, entry: Dictionary) -> bool:
	var job_id: String = String(entry.get("odd_job", ""))
	if job_id == "":
		return false
	var job: Dictionary = (_data.needs_cfg("odd_jobs").get(job_id, {}) as Dictionary)
	if job.is_empty():
		return false
	var skill: String = String(job.get("skill", ""))
	return skill != "" and u.skill_level(skill) < int(job.get("max_level", 1))


# ---------------------------------------------------------------- Этап C: пересмотр при появлении лучшей работы

func _is_work_kind(kind: String) -> bool:
	return kind == Unit.ORDER_GATHER or kind == Unit.ORDER_BUILD \
		or kind == Unit.ORDER_PRODUCE or kind == Unit.ORDER_ODD_JOB or kind == Unit.ORDER_MINE or kind == Unit.ORDER_HAUL \
		or kind == Unit.ORDER_FORAGE_HAUL or kind == Unit.ORDER_HUNT or kind == Unit.ORDER_HUNT_HAUL \
		or kind == Unit.ORDER_CARRY


## Вид работы, которой соответствует текущий автоматический приказ ("" — неизвестно).
func _current_work_type(world: WorldState, u: Unit) -> String:
	var ids: Array[String] = _data.work_type_ids()
	match u.order_kind:
		Unit.ORDER_GATHER:
			var sector0: Sector = world.get_sector(u.sector_id)
			var c0: SectorCell = sector0.cell_at_vec(u.order_cell) if sector0 != null else null
			if c0 != null and c0.resource == "berries":
				return "foraging"
			return "mining"
		Unit.ORDER_FORAGE_HAUL:
			return "foraging"
		Unit.ORDER_HUNT, Unit.ORDER_HUNT_HAUL:
			return "hunting"
		Unit.ORDER_BUILD:
			return "construction"
		Unit.ORDER_MINE:
			return "mining"
		Unit.ORDER_HAUL:
			return "mining"
		Unit.ORDER_CARRY:
			return "haul"
		Unit.ORDER_ODD_JOB:
			for wt: String in ids:
				var odd: Dictionary = _data.work_type_entry(wt)
				if String(odd.get("odd_job", "")) == u.order_job and u.order_job != "":
					return wt
			return ""
		Unit.ORDER_PRODUCE:
			var b: Building = world.get_building(u.order_task_id)
			if b == null:
				return ""
			var rid: String = _recipe_of(b)
			if rid == "":
				return ""
			var recipe: Dictionary = _data.recipe_entry(rid)
			if recipe.is_empty():
				return ""
			var skill: String = _data.requires_skill(recipe)
			if skill == "":
				return ""
			for wt2: String in ids:
				if wt2 == "mining" or wt2 == "construction" or wt2 == "haul" or wt2 == "clean":
					continue
				if _data.requires_skill(_data.work_type_entry(wt2)) == skill:
					return wt2
			return ""
	return ""


## Строго более выгодная позиция: больше число приоритета, при равенстве — раньше в order.
static func _ranks_before(priority_value: int, order_index: int, current_priority: int, current_index: int) -> bool:
	if current_index < 0:
		return false
	return priority_value > current_priority or (priority_value == current_priority and order_index < current_index)


## Есть ли структурно доступная работа, которая по приоритету выше текущей (только чтение).
func _higher_work_possible(world: WorldState, u: Unit) -> bool:
	var current: String = _current_work_type(world, u)
	if current == "":
		return false
	var ids: Array[String] = _data.work_type_ids()
	var cur_idx: int = ids.find(current)
	var cur_prio: int = u.priority_of(current)
	if cur_idx < 0:
		return false
	for i: int in range(ids.size()):
		var wt: String = ids[i]
		if wt == current:
			continue
		var p: int = u.priority_of(wt)
		if p <= 0 or not _ranks_before(p, i, cur_prio, cur_idx):
			continue
		var entry: Dictionary = _data.work_type_entry(wt)
		var skill: String = _data.requires_skill(entry)
		if _data.requires_failure(entry, u.skill_level(skill)) != "":
			continue
		if _work_available(world, u, wt, entry):
			return true
	return false


## Проверка доступности вида работы без изменения заказа/пути колониста.
func _work_available(world: WorldState, u: Unit, work_type: String, entry: Dictionary) -> bool:
	match work_type:
		"mining":
			return _operational_mine(world, u) != null or not _mining_candidates(world, u).is_empty()
		"construction":
			return _first_construction_candidate(world, u) != null
		"foraging":
			return not _foraging_candidates(world, u).is_empty()
		"hunting":
			return _has_hunt_tech(world, u) and _hunting_needed(world, u) and not _hunt_candidates(world, u).is_empty()
		"haul":
			if not _carrier_target(world, u).is_empty():
				return true
			return _odd_available(u, entry)
		"clean":
			return _odd_available(u, entry)
		_:
			return _production_candidate(world, u, work_type, entry) != null


## Попытка перейти на более важную работу. Если назначить строго лучший вариант не удалось
## (например, точка ресурса/здание недостижимы), прежний приказ и путь восстанавливаются.
func _maybe_upgrade_auto_work(world: WorldState, u: Unit) -> void:
	if not _is_work_kind(u.order_kind) or not _higher_work_possible(world, u):
		return
	# Лесной/рудный цикл: колонист с полными руками сначала доносит груз до склада/лесопилки,
	# а уже потом переключается на более важную работу (иначе груз зависал бы в руках).
	if u.order_kind == Unit.ORDER_HAUL and u.carry_amount > 0:
		return
	# Носильщик с грузом сначала доносит его до здания-получателя.
	if u.order_kind == Unit.ORDER_CARRY and u.carry_amount > 0:
		return
	# Ягоды/охота: не бросаем набранный груз и шкуры при смене приоритета.
	if u.order_kind == Unit.ORDER_FORAGE_HAUL or u.order_kind == Unit.ORDER_HUNT or u.order_kind == Unit.ORDER_HUNT_HAUL:
		if u.carry_amount > 0 or u.hunt_hides_pending > 0:
			return
	if u.order_kind == Unit.ORDER_GATHER and u.carry_type == "berries" and u.carry_amount > 0:
		return
	var previous: String = _current_work_type(world, u)
	var snapshot: Dictionary = _save_order(u)
	var chosen: String = _assign_best_work(world, u)
	var ids: Array[String] = _data.work_type_ids()
	var better: bool = chosen != "" and previous != "" and _ranks_before(
		u.priority_of(chosen), ids.find(chosen), u.priority_of(previous), ids.find(previous))
	if better:
		_log_assignment(world, u, chosen)
	else:
		_restore_order(u, snapshot)


func _save_order(u: Unit) -> Dictionary:
	return {
		"kind": u.order_kind, "cell": u.order_cell, "task": u.order_task_id,
		"job": u.order_job, "skill": u.order_skill, "auto": u.auto_order,
		"path": u.path.duplicate(), "progress": u.move_progress,
		"blocked": u.blocked_ticks, "render": u.render_pos,
		"chop": u.chop_progress, "source": u.haul_source_cell,
		"hunt_cd": u.hunt_cooldown, "hunt_hides": u.hunt_hides_pending,
	}


func _restore_order(u: Unit, snap: Dictionary) -> void:
	u.order_kind = String(snap.get("kind", Unit.ORDER_NONE))
	u.order_cell = snap.get("cell", Vector2i(-1, -1)) as Vector2i
	u.order_task_id = int(snap.get("task", 0))
	u.order_job = String(snap.get("job", ""))
	u.order_skill = String(snap.get("skill", ""))
	u.auto_order = bool(snap.get("auto", false))
	u.path.assign(snap.get("path", []) as Array)
	u.move_progress = float(snap.get("progress", 0.0))
	u.blocked_ticks = int(snap.get("blocked", 0))
	u.render_pos = snap.get("render", Vector2(u.cell.x, u.cell.y)) as Vector2
	u.chop_progress = float(snap.get("chop", 0.0))
	u.haul_source_cell = snap.get("source", Vector2i(-1, -1)) as Vector2i
	u.hunt_cooldown = float(snap.get("hunt_cd", 0.0))
	u.hunt_hides_pending = int(snap.get("hunt_hides", 0))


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
