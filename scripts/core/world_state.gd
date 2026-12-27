class_name WorldState
extends RefCounted
## Полное состояние мира: планета, тик, юниты, колонии, склады, исследования по игрокам.
## Не зависит от узлов сцены: логика работает с этим объектом напрямую.
##
## Этап 5 (мультиплеер-заготовка):
##  - techs / research / production / запись склада хранятся ПО player_id (раздел 2.9);
##  - command_queue — очередь команд по тикам (раздел 2.2), входит в state_hash;
##  - state_hash() / player_state_hash(player) — хеш состояния (раздел 2.7);
##  - system_rngs — отдельный DetRng каждой системы (раздел 2.5).

var planet: Planet = null
var rng: DetRng = DetRng.new(1)
var tick: int = 0

## Юниты: id -> Unit.
var units: Dictionary = {}
var next_unit_id: int = 1
## Дикая природа: животные id -> {id, species, sector_id, cell: Vector2i, den_id,
## state, hp, max_hp, timer, hop_timer}. Норы живут в Sector.dens (генерируются с картой).
var animals: Dictionary = {}
var next_animal_id: int = 1
## true — стартовые зайцы уже выпущены из нор (первый тик WildlifeSystem).
var wildlife_initialized: bool = false

## Колонии: id -> Colony.
var colonies: Dictionary = {}
var next_colony_id: int = 1
## Задачи на работу: id -> WorkTask.
var work_tasks: Dictionary = {}
var next_task_id: int = 1
## Постройки: id -> Building (владелец — colony_id в самом здании).
var buildings: Dictionary = {}
var next_building_id: int = 1
## Склады поселений: id -> Stockpile (у колонии один склад; stock общий с Colony.stock).
var stockpiles: Dictionary = {}
var next_stockpile_id: int = 1

## Технологии: player_id -> {tech_id: true} (дерево у каждого игрока своё, shared = false).
var techs: Dictionary = {}
## Активные исследования: player_id -> {tech_id: progress_seconds} (очереди нет — допущение).
var research: Dictionary = {}
## Очередь исследований (WC3-style): player_id -> Array[String]; [0] — активная технология.
## Прогресс хранится в research[player_id][tech_id] только у активной; остальные ждут с 0.
## Очередь входит в player_state_hash/state_hash.
var research_queue: Dictionary = {}
## Очередь производства: player_id -> {building_id: {"recipe": recipe_id, "progress": float}}.
var production: Dictionary = {}

## Очередь команд по тикам (раздел 2.2).
var command_queue: CommandQueue = CommandQueue.new()
## Порядковый номер команд (seq): сквозной счётчик мира, входит в хеш состояния.
var next_command_seq: int = 1
## Хеши состояния по расписанию: tick -> hash (раздел 2.7).
var state_hashes: Dictionary = {}
## ГПСЧ систем: system_name -> DetRng (раздел 2.5).
var system_rngs: Dictionary = {}

## Этап 6 (глобальная карта): разведанные секторы по игроку: player_id -> {sector_id: true}.
## Заготовка тумана войны: видно только то, что открыто игроку.
var explored: Dictionary = {}
## Кулдаун грабежа: colony_id -> тик, до которого грабить нельзя (включительно).
var loot_cooldowns: Dictionary = {}
## Союзы (заготовка): player_id -> {other_player_id: true}. В этой версии не создаются.
var alliances: Dictionary = {}

## Игроки (id фракций): 1..N. Слоты из лобби задают порядок.
var player_ids: Array[int] = [1]
## Слоты лобби: [{index, player_id, faction, nickname}] (раздел 2.10).
var slots: Array[Dictionary] = []

## Игровые часы (скорость и пауза). ЧАСТЬ СОСТОЯНИЯ МИРА, а не отдельного экрана:
## темп игры общий для всех игроков, поэтому смена скорости — это команда TIME_CONTROL,
## которая меняет этот объект, а симуляция читает его же.
var clock: GameClock = GameClock.new()

## Журнал решений (этап 2, отладка): последние ≤ 50 записей «почему колонист так делает».
## НЕ входит в state_hash и не влияет на симуляцию — чисто отладочная подсказка.
var decision_log: DecisionLog = DecisionLog.new()


## Часы игры (общие для всех игроков).
func time_clock() -> GameClock:
	return clock


## Записать причину решения колониста в журнал отладки (не в state_hash).
func log_decision(unit: Unit, kind: String, reason: String) -> void:
	if unit == null or reason == "":
		return
	decision_log.add(tick, unit.id, kind, reason)


func get_sector(sector_id: int) -> Sector:
	if planet == null:
		return null
	return planet.get_sector(sector_id)


func get_colony(colony_id: int) -> Colony:
	return colonies.get(colony_id, null) as Colony


func get_building(building_id: int) -> Building:
	return buildings.get(building_id, null) as Building


func get_animal(animal_id: int) -> Dictionary:
	return animals.get(animal_id, {}) as Dictionary


func get_den(den_id: int) -> Dictionary:
	if planet == null:
		return {}
	var sids: Array = []
	for s: Sector in planet.sectors:
		sids.append(s.id)
	sids.sort()
	for sid: Variant in sids:
		var s: Sector = get_sector(int(sid))
		if s == null:
			continue
		for den: Dictionary in s.dens:
			if int(den.get("id", 0)) == den_id:
				return den
	return {}


## Норы сектора (пустой массив, если сектора нет).
func dens_in_sector(sector_id: int) -> Array[Dictionary]:
	var s: Sector = get_sector(sector_id)
	if s == null:
		return []
	return s.dens


## Животные сектора в детерминированном порядке id.
func animals_in_sector(sector_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids: Array = animals.keys()
	ids.sort()
	for key: Variant in ids:
		var a: Dictionary = animals[key] as Dictionary
		if int(a.get("sector_id", -1)) == sector_id:
			out.append(a)
	return out


## Животные в конкретной клетке сектора (по возрастанию id).
func animals_at(sector_id: int, cell: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a: Dictionary in animals_in_sector(sector_id):
		if a.get("cell", Vector2i(-1, -1)) == cell:
			out.append(a)
	return out


## Нора в клетке сектора ({} — нет).
func den_at(sector_id: int, cell: Vector2i) -> Dictionary:
	for den: Dictionary in dens_in_sector(sector_id):
		if den.get("cell", Vector2i(-1, -1)) == cell:
			return den
	return {}


func get_task(task_id: int) -> WorkTask:
	return work_tasks.get(task_id, null) as WorkTask


func get_stockpile(stockpile_id: int) -> Stockpile:
	return stockpiles.get(stockpile_id, null) as Stockpile


## Колонии фракции в порядке id (детерминированный обход).
func colonies_of(owner: int) -> Array[Colony]:
	var out: Array[Colony] = []
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.owner == owner:
			out.append(c)
	return out


## Колония, которой принадлежит клетка (та же секторная клетка центра колонии).
func colony_at(sector_id: int, cell: Vector2i) -> Colony:
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.sector_id == sector_id and c.cell == cell:
			return c
	return null


## Создать колонию в клетке сектора. Не проверяет валидность места — это делает команда.
## Вместе с колонией создаётся её склад (Stockpile) с player_id и общим stock.
func create_colony(owner: int, sector_id: int, cell: Vector2i) -> Colony:
	var c: Colony = Colony.new()
	c.id = next_colony_id
	next_colony_id += 1
	c.owner = owner
	c.sector_id = sector_id
	c.cell = cell
	c.founded_tick = tick
	c.name = "Поселение %d" % c.id
	colonies[c.id] = c
	var sp: Stockpile = Stockpile.new()
	sp.id = next_stockpile_id
	next_stockpile_id += 1
	sp.player_id = owner
	sp.colony_id = c.id
	sp.stock = c.stock  # один и тот же Dictionary
	stockpiles[sp.id] = sp
	c.stockpile_id = sp.id
	return c


## Склады игрока (по возрастанию id).
func stockpiles_of(player_id: int) -> Array[Stockpile]:
	var out: Array[Stockpile] = []
	var ids: Array = stockpiles.keys()
	ids.sort()
	for key: Variant in ids:
		var sp: Stockpile = stockpiles[key]
		if sp.player_id == player_id:
			out.append(sp)
	return out


## Сколько ресурса у игрока суммарно по всем его складам.
func player_stock_of(player_id: int, res_id: String) -> float:
	var sum: float = 0.0
	for sp: Stockpile in stockpiles_of(player_id):
		sum += sp.stock_of(res_id)
	return sum


## Суммарное количество ресурса по всем складам всех игроков.
func total_stock_of(res_id: String) -> float:
	var sum: float = 0.0
	for key: Variant in stockpiles.keys():
		sum += (stockpiles[key] as Stockpile).stock_of(res_id)
	return sum


## Хватает ли складов игрока на cost (ничего не меняет).
func player_can_pay(player_id: int, cost: Dictionary) -> bool:
	for res_id: Variant in cost.keys():
		if player_stock_of(player_id, String(res_id)) + 1e-6 < float(cost[res_id]):
			return false
	return true


## Списать cost со складов игрока (по порядку id). Если не хватает — false и ничего не меняется.
func player_pay(player_id: int, cost: Dictionary) -> bool:
	for res_id: Variant in cost.keys():
		if player_stock_of(player_id, String(res_id)) + 1e-6 < float(cost[res_id]):
			return false
	for res_id: Variant in cost.keys():
		var left: float = float(cost[res_id])
		for sp: Stockpile in stockpiles_of(player_id):
			if left <= 0.0:
				break
			var have: float = sp.stock_of(String(res_id))
			var take: float = minf(have, left)
			sp.stock[String(res_id)] = have - take
			left -= take
	return true


## Поставить задачу на работу над зданием/стадией/основанием колонии.
func add_work_task(kind: String, colony_id: int, cell: Vector2i, work_required: float, building: Building = null, sector_id: int = -1, owner: int = 0) -> WorkTask:
	var task: WorkTask = WorkTask.new()
	task.id = next_task_id
	next_task_id += 1
	task.kind = kind
	task.colony_id = colony_id
	task.cell = cell
	task.work_required = maxf(work_required, 0.0)
	task.building = building
	task.owner = owner
	var colony: Colony = get_colony(colony_id)
	if sector_id >= 0:
		task.sector_id = sector_id
	elif colony != null:
		task.sector_id = colony.sector_id
	elif building != null:
		task.sector_id = building.sector_id
	work_tasks[task.id] = task
	return task


## Создать стройплощадку здания в колонии (без оплаты — оплата в команде).
## Добавить здание. footprint/cells берутся из buildings.json (1..6) и считаются
## BuildingFootprint от центра cell (можно передать готовые cells). Все клетки footprint
## помечаются occupant_id=building.id / occupant_kind="building" (центр тоже).
func add_building(colony: Colony, type_id: String, sector_id: int, cell: Vector2i, work_required: float, cells_in: Array = []) -> Building:
	var b: Building = Building.new()
	b.id = next_building_id
	next_building_id += 1
	b.colony_id = colony.id
	b.type_id = type_id
	b.sector_id = sector_id
	b.cell = cell
	b.work_required = maxf(work_required, 0.0)
	b.complete = b.work_required <= 0.0
	var be: Dictionary = GameData.get_instance().building_entry(type_id)
	b.footprint = clampi(int(be.get("footprint", 1)), 1, BuildingFootprint.MAX_SIZE)
	var sector: Sector = get_sector(sector_id)
	if not cells_in.is_empty():
		b.cells.clear()
		for p: Variant in cells_in:
			b.cells.append(p as Vector2i)
		b.footprint = maxi(b.footprint, b.cells.size())
	else:
		b.cells = BuildingFootprint.cells(cell, b.footprint, sector)
	if b.cells.is_empty():
		b.cells.append(cell)
	b.worker_slots = maxi(1, int(be.get("worker_slots", 1)))
	b.storage_slots = maxi(0, int(be.get("storage_slots", 1)))
	buildings[b.id] = b
	colony.buildings.append(b)
	# Занимаем все клетки footprint (центральная — тоже). Юниты на клетках остаются.
	if sector != null:
		for pos: Vector2i in b.cells:
			var c: SectorCell = sector.cell_at_vec(pos)
			if c != null:
				c.occupant_id = b.id
				c.occupant_kind = "building"
	return b


## Убрать задачу по id.
func remove_task(task_id: int) -> void:
	work_tasks.erase(task_id)


# ---------------------------------------------------------------- Технологии и исследования (по player_id)

func _player_techs(player_id: int) -> Dictionary:
	if not techs.has(player_id):
		techs[player_id] = {}
	return techs[player_id] as Dictionary


func has_tech(tech_id: String, player_id: int = 1) -> bool:
	return bool(_player_techs(player_id).get(tech_id, false))


func unlock_tech(tech_id: String, player_id: int = 1) -> void:
	_player_techs(player_id)[tech_id] = true
	(research.get(player_id, {}) as Dictionary).erase(tech_id)
	var q: Array = research_queue.get(player_id, []) as Array
	var idx: int = q.find(tech_id)
	if idx >= 0:
		var was_active: bool = idx == 0
		q.remove_at(idx)
		if was_active and not q.is_empty():
			if not research.has(player_id):
				research[player_id] = {}
			(research[player_id] as Dictionary)[String(q[0])] = 0.0


## Очередь исследований игрока (копия): [0] — активная, далее — ожидающие.
## ВАЖНО: поле-словарь называется research_queue, поэтому метод — get_research_queue().
func get_research_queue(player_id: int) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = research_queue.get(player_id, [])
	if raw is Array:
		for t: Variant in (raw as Array):
			out.append(String(t))
	return out


## Внутренняя ссылка на очередь игрока (создаёт пустой массив при отсутствии).
func _queue_ref(player_id: int) -> Array:
	if not research_queue.has(player_id) or not (research_queue[player_id] is Array):
		research_queue[player_id] = []
	return research_queue[player_id] as Array


func is_research_queued(player_id: int, tech_id: String) -> bool:
	return _queue_ref(player_id).has(tech_id)


## Активная (изучаемая сейчас) технология игрока — первая в очереди ("" — очередь пуста).
func active_research(player_id: int) -> String:
	var q: Array = research_queue.get(player_id, []) as Array
	if q.is_empty():
		return ""
	return String(q[0])


func research_progress(player_id: int, tech_id: String) -> float:
	var r: Dictionary = research.get(player_id, {}) as Dictionary
	return float(r.get(tech_id, 0.0))


## Доля прогресса технологии 0..1 (для UI; 1.0 — уже изучена).
func research_progress_frac(player_id: int, tech_id: String) -> float:
	if has_tech(tech_id, player_id):
		return 1.0
	var entry: Dictionary = GameData.get_instance().tech_entry(tech_id)
	var need: float = maxf(float(entry.get("time", 1.0)), 0.001)
	return clampf(research_progress(player_id, tech_id) / need, 0.0, 1.0)


func start_research(player_id: int, tech_id: String) -> void:
	# Совместимость со старым API: постановка в очередь (если ещё не изучена/не в очереди).
	enqueue_research(player_id, tech_id)


## Добавить технологию в конец очереди. Первая в очереди становится активной.
## Стоимость списывает команда START_RESEARCH ДО вызова; здесь только состояние.
## false — уже изучена или уже в очереди.
func enqueue_research(player_id: int, tech_id: String) -> bool:
	if tech_id == "" or has_tech(tech_id, player_id):
		return false
	var q: Array = _queue_ref(player_id)
	if q.has(tech_id):
		return false
	q.append(tech_id)
	if not research.has(player_id):
		research[player_id] = {}
	(research[player_id] as Dictionary)[tech_id] = 0.0
	return true


## Убрать технологию из очереди (активную тоже). Прогресс удаляется.
## Если убрана активная — следующая становится активной с прогрессом 0.
## true — технология была в очереди. Возврат материалов — в CommandProcessor.
func remove_research(player_id: int, tech_id: String) -> bool:
	var q: Array = research_queue.get(player_id, []) as Array
	var idx: int = q.find(tech_id)
	if idx < 0:
		return false
	var old_active: String = String(q[0])
	q.remove_at(idx)
	(research.get(player_id, {}) as Dictionary).erase(tech_id)
	if not q.is_empty() and String(q[0]) != old_active:
		if not research.has(player_id):
			research[player_id] = {}
		(research[player_id] as Dictionary)[String(q[0])] = 0.0
	return true


## Синонимы для UI/тестов: отмена/удаление из очереди.
func remove_from_queue(player_id: int, tech_id: String) -> bool:
	return remove_research(player_id, tech_id)


func cancel_research(player_id: int, tech_id: String) -> bool:
	return remove_research(player_id, tech_id)


## Сдвинуть технологию в очереди на delta позиций (-1 — выше, +1 — ниже).
## Если меняется активная (голова очереди), прогресс прежней активной сбрасывается,
## новая активная стартует с 0. Перестановка внутри хвоста прогресс не трогает.
func move_research(player_id: int, tech_id: String, delta: int) -> bool:
	var q: Array = research_queue.get(player_id, []) as Array
	var idx: int = q.find(tech_id)
	if idx < 0 or delta == 0:
		return false
	var target: int = clampi(idx + delta, 0, q.size() - 1)
	if target == idx:
		return false
	var old_active: String = String(q[0])
	q.remove_at(idx)
	q.insert(target, tech_id)
	var new_active: String = String(q[0])
	if new_active != old_active:
		if not research.has(player_id):
			research[player_id] = {}
		(research[player_id] as Dictionary).erase(old_active)
		(research[player_id] as Dictionary)[new_active] = 0.0
	return true


func move_research_up(player_id: int, tech_id: String) -> bool:
	return move_research(player_id, tech_id, -1)


func move_research_down(player_id: int, tech_id: String) -> bool:
	return move_research(player_id, tech_id, 1)


## Доступна ли технология для постановки в очередь: существует, не изучена, не в очереди,
## все requires изучены. Наличие материалов проверяет команда/UI отдельно.
func tech_available(player_id: int, tech_id: String) -> bool:
	if tech_id == "" or has_tech(tech_id, player_id) or is_research_queued(player_id, tech_id):
		return false
	var entry: Dictionary = GameData.get_instance().tech_entry(tech_id)
	if entry.is_empty():
		return false
	for req: Variant in (entry.get("requires", []) as Array):
		if not has_tech(String(req), player_id):
			return false
	return true


## Сохранение/восстановление research-состояния игрока (round-trip для сейва/сети).
## Формат: {"queue": Array[String], "progress": {tech_id: seconds}}.
func research_to_dict(player_id: int) -> Dictionary:
	return {
		"queue": get_research_queue(player_id),
		"progress": (research.get(player_id, {}) as Dictionary).duplicate(true),
	}


func research_from_dict(player_id: int, state: Dictionary) -> void:
	var q: Array = []
	for t: Variant in (state.get("queue", []) as Array):
		q.append(String(t))
	research_queue[player_id] = q
	research[player_id] = (state.get("progress", {}) as Dictionary).duplicate(true)


func set_research_progress(player_id: int, tech_id: String, value: float) -> void:
	if not research.has(player_id):
		research[player_id] = {}
	(research[player_id] as Dictionary)[tech_id] = value


func _player_production(player_id: int) -> Dictionary:
	if not production.has(player_id):
		production[player_id] = {}
	return production[player_id] as Dictionary


## Доступен ли ресурс для добычи (учитывает requires_tech из resources.json и технологии игрока).
func is_resource_unlocked(res_id: String, data: GameData, player_id: int = 1) -> bool:
	var entry: Dictionary = data.resource_entry(res_id)
	var tech: String = String(entry.get("requires_tech", ""))
	if tech == "":
		return true
	return has_tech(tech, player_id)


# ---------------------------------------------------------------- Этап 6: глобальная карта

## Поселение в секторе (первое по id) или null.
func colony_in_sector(sector_id: int) -> Colony:
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.sector_id == sector_id:
			return c
	return null


## Юниты игрока owner_id в секторе (живые защитники / атакующие).
func units_in_sector(sector_id: int, owner_id: int = -1) -> Array[Unit]:
	var out: Array[Unit] = []
	var ids: Array = units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = units[key]
		if u == null or u.sector_id != sector_id:
			continue
		if owner_id >= 0 and u.owner != owner_id:
			continue
		out.append(u)
	return out


## Открыт ли сектор игроку (разведан). Свои секторы видны всегда.
func is_sector_known(player_id: int, sector_id: int) -> bool:
	var s: Sector = get_sector(sector_id)
	if s != null and s.owner == player_id:
		return true
	var e: Dictionary = explored.get(player_id, {}) as Dictionary
	return bool(e.get(sector_id, false))


func mark_explored(player_id: int, sector_id: int) -> void:
	if not explored.has(player_id):
		explored[player_id] = {}
	(explored[player_id] as Dictionary)[sector_id] = true


## Активен ли кулдаун грабежа у поселения на текущем тике.
func loot_blocked(colony_id: int) -> bool:
	return tick < int(loot_cooldowns.get(colony_id, -1))


func set_loot_cooldown(colony_id: int, until_tick: int) -> void:
	loot_cooldowns[colony_id] = until_tick


## Расстояние в переходах по графу соседей между сектором и ближайшим поселением игрока.
## -1 — недостижимо.
func settlement_distance(player_id: int, sector_id: int) -> int:
	var starts: Array[int] = []
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.owner == player_id:
			starts.append(c.sector_id)
	if starts.is_empty():
		return -1
	if starts.has(sector_id):
		return 0
	var dist: Dictionary = {}
	var queue: Array[int] = []
	for s0: int in starts:
		dist[s0] = 0
		queue.append(s0)
	var head: int = 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		var sector: Sector = get_sector(cur)
		if sector == null:
			continue
		for nb: int in sector.neighbors:
			if dist.has(nb):
				continue
			dist[nb] = int(dist[cur]) + 1
			if nb == sector_id:
				return int(dist[nb])
			queue.append(nb)
	return -1


## Можно ли основать поселение в секторе: "" — можно, иначе причина.
## cost и sector_min_distance — из colony.json -> found (вспомогательное, применяется в команде).
func found_failure(player_id: int, sector_id: int, cost: Dictionary, sector_min_distance: int) -> String:
	var s: Sector = get_sector(sector_id)
	if s == null:
		return "no sector"
	if colony_in_sector(sector_id) != null:
		return "sector_occupied"
	if s.owner != 0:
		return "sector_owned"
	var hops: int = settlement_distance(player_id, sector_id)
	if hops < 0 or hops < sector_min_distance:
		return "too_close"
	if not player_can_pay(player_id, cost):
		return "not enough resources"
	if s.passable_count() <= 0:
		return "no passable cell"
	return ""


# ---------------------------------------------------------------- Спавн и удаление юнитов

func spawn_unit(owner: int, sector_id: int, cell: Vector2i, data: GameData = null) -> Unit:
	var u: Unit = Unit.new()
	u.id = next_unit_id
	next_unit_id += 1
	u.owner = owner
	u.sector_id = sector_id
	u.cell = cell
	u.render_pos = Vector2(cell.x, cell.y)
	if data != null:
		u.satiety = float(data.needs_cfg("satiety").get("start", 1.0))
	units[u.id] = u
	var sector: Sector = get_sector(sector_id)
	if sector != null:
		var c: SectorCell = sector.cell_at_vec(cell)
		if c != null and c.can_unit_enter(max_units_per_cell(data)):
			c.add_unit(u.id, max_units_per_cell(data))
	return u


func max_units_per_cell(data: GameData = null) -> int:
	if data == null:
		data = GameData.get_instance()
	return data.max_units_per_cell() if data != null else 200


## Спавн колониста: поля из colonists.json (type_id), стартовые навыки из colonists.json.
## Старые id навыков (gather/build) мигрируют в новые (mining/construction).
## Этап A: профиль (пол/возраст) и имя, расписание и приоритеты работ.
##  - profile_index >= 0 — стартовый колонист: пол и возраст берутся из colonists.json -> profiles[profile_index];
##  - иначе (рождение в игре и любые другие) — пол, возраст и имя через DetRng, засеянный
##    FNV-1a от seed мира и id юнита: результат одинаков на всех машинах.
func spawn_colonist(owner: int, sector_id: int, cell: Vector2i, data: GameData, profile_index: int = -1) -> Unit:
	if data == null:
		return null
	var type_id: String = "settler"
	if data.colonist_entry(type_id).is_empty():
		var ids: Array[String] = data.colonist_ids()
		if ids.is_empty():
			return null
		type_id = ids[0]
	var entry: Dictionary = data.colonist_entry(type_id)
	var u: Unit = spawn_unit(owner, sector_id, cell, data)
	u.type_id = type_id
	u.max_hp = float(entry.get("hp", 60.0))
	u.hp = u.max_hp
	u.speed = float(entry.get("speed", 2.0))
	u.carry_capacity = maxi(1, int(entry.get("carry_capacity", 5)))
	var start_skills: Dictionary = entry.get("skills", {}) as Dictionary
	for key: Variant in start_skills.keys():
		u.skills[Unit.migrate_skill_id(String(key))] = int(start_skills[key])
	u.schedule = Unit.default_schedule(data)
	u.priorities = Unit.default_priorities(data)
	_assign_profile(u, entry, data, profile_index)
	return u


## Пол, возраст и имя колониста. Стартовый профиль — из colonists.json (profiles[index]),
## остальные — детерминированно через DetRng(FNV-1a(seed мира | id юнита)).
func _assign_profile(u: Unit, entry: Dictionary, data: GameData, profile_index: int) -> void:
	var world_seed: int = planet.seed_value if planet != null else 0
	var rng: DetRng = DetRng.new(fnv1a_32("%d|unit|%d" % [world_seed, u.id]))
	var profile: Dictionary = {}
	var profiles: Array = entry.get("profiles", []) as Array
	if profile_index >= 0 and profile_index < profiles.size():
		profile = profiles[profile_index] as Dictionary
	var genders: Array = entry.get("genders", []) as Array
	if genders.is_empty():
		genders = data.gender_ids()
	var gender: String = String(profile.get("gender", ""))
	if gender == "" and not genders.is_empty():
		gender = String(genders[rng.randi_range(0, genders.size() - 1)])
	var age: int = int(profile.get("age", 0))
	if age <= 0:
		var age_range: Array = entry.get("age_range", [18, 40]) as Array
		var lo: int = int(age_range[0]) if age_range.size() >= 2 else 18
		var hi: int = int(age_range[1]) if age_range.size() >= 2 else 40
		if hi < lo:
			hi = lo
		age = rng.randi_range(lo, hi)
	u.gender = gender
	u.age = age
	var pool_names: Array[String] = data.names_for_gender(gender)
	if not pool_names.is_empty():
		u.name = pool_names[rng.randi_range(0, pool_names.size() - 1)]


## Удалить юнита. Если drop_items = true, экипировка остаётся на клетке (этап 5, п. 4.5).
func remove_unit(unit: Unit, drop_items: bool = true) -> void:
	if unit == null:
		return
	var sector: Sector = get_sector(unit.sector_id)
	if sector != null:
		var c: SectorCell = sector.cell_at_vec(unit.cell)
		if c != null:
			c.remove_unit(unit.id)
			if drop_items:
				for item_id: String in unit.equipped_items():
					c.dropped_items.append(item_id)
	unit.equipment = {"weapon": "", "armour": "", "tool": "", "headwear": "", "footwear": ""}
	units.erase(unit.id)


func units_of(owner: int) -> Array[Unit]:
	var out: Array[Unit] = []
	var ids: Array = units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = units[key]
		if u.owner == owner:
			out.append(u)
	return out


# ---------------------------------------------------------------- ГПСЧ систем и хеш состояния

## FNV-1a (32 бита) — своя реализация вместо String.hash(): поведение встроенного
## хеша может меняться между версиями движка.
static func fnv1a_32(text: String, seed_value: int = 2166136261) -> int:
	var h: int = seed_value & 0xFFFFFFFF
	for i: int in range(text.length()):
		h = (h ^ (text.unicode_at(i) & 0xFF)) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return h


## Seed ГПСЧ системы: FNV-1a(world seed, system name).
static func system_seed(world_seed: int, system_name_value: String) -> int:
	return fnv1a_32("%d|%s" % [world_seed, system_name_value])


## Свой DetRng для системы (создаётся при первом обращении; последовательности
## существующих систем не зависят от появления новых).
func rng_for_system(system_name_value: String) -> DetRng:
	if system_rngs.has(system_name_value):
		return system_rngs[system_name_value] as DetRng
	var world_seed: int = planet.seed_value if planet != null else 0
	var r: DetRng = DetRng.new(system_seed(world_seed, system_name_value))
	system_rngs[system_name_value] = r
	return r


## Каноническая запись значения: ключи словарей сортируются, float округляется до 1e-4.
static func canonical(value: Variant) -> String:
	if value is Dictionary:
		var d: Dictionary = value
		var keys: Array[String] = []
		for k: Variant in d.keys():
			keys.append(String(k))
		keys.sort()
		var parts: Array[String] = []
		for k: String in keys:
			parts.append(k + "=" + canonical(d.get(k)))
		return "{" + ",".join(parts) + "}"
	if value is Array:
		var parts2: Array[String] = []
		for item: Variant in (value as Array):
			parts2.append(canonical(item))
		return "[" + ",".join(parts2) + "]"
	if value is bool:
		return "1" if bool(value) else "0"
	if value is float:
		return "%.4f" % float(value)
	if value is Vector2i:
		var v: Vector2i = value
		return "%d:%d" % [v.x, v.y]
	return str(value)


## Часть хеша, относящаяся только к игроку player_id: его юниты, склады, колонии,
## здания, технологии/исследования и производство. Прогресс исследований другого
## игрока эту часть не меняет (раздел 2.9).
func player_state_hash(player_id: int) -> int:
	var lines: Array[String] = []
	var uids: Array = units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = units[key]
		if u.owner != player_id:
			continue
		var sk: Dictionary = {}
		for k: Variant in u.skills.keys():
			sk[String(k)] = int(u.skills[k])
		var xp: Dictionary = {}
		for k: Variant in u.skill_xp.keys():
			xp[String(k)] = float(u.skill_xp[k])
		lines.append("u %d sect=%d cell=%d:%d owner=%d hp=%.4f s=%.4f skills=%s xp=%s eq=%s order=%s at=%s in_combat=%d job=%s skill=%s prof=%s sched=%s week=%s prio=%s auto=%d carry=%s:%d/%d travel=%d:%d hides=%d cd=%.4f" % [
			u.id, u.sector_id, u.cell.x, u.cell.y, u.owner, u.hp, u.satiety,
			canonical(sk), canonical(xp), canonical(u.equipment), u.order_kind,
			"%d:%d" % [u.order_cell.x, u.order_cell.y], 1 if u.in_combat else 0,
			u.order_job, u.order_skill,
			"%s|%s|%d" % [u.name, u.gender, u.age], canonical(u.schedule), canonical(u.weekly_schedule), canonical(u.priorities),
			1 if u.auto_order else 0, u.carry_type, u.carry_amount, u.carry_capacity, u.travel_target_sector, u.travel_target_cell.x,
			u.hunt_hides_pending, u.hunt_cooldown])
		lines.append("u_origin %d origin=%s traits=%s tp=%d" % [
			u.id, u.origin_id, ",".join(PackedStringArray(u.traits)), u.trait_points])
	for sp: Stockpile in stockpiles_of(player_id):
		lines.append("stockpile %d colony=%d %s" % [sp.id, sp.colony_id, canonical(sp.stock)])
	for key: Variant in colonies.keys():
		var c: Colony = colonies[key]
		if c.owner != player_id:
			continue
		lines.append("colony %d sector=%d cell=%d:%d stage=%d pop=%d fert=%.4f stock=%s" % [
			c.id, c.sector_id, c.cell.x, c.cell.y, c.stage, c.population, c.fertility, canonical(c.stock)])
		for b: Building in c.buildings:
			lines.append("b %d %s %d:%d done=%d w=%.4f/%.4f recipe=%s status=%s" % [
				b.id, b.type_id, b.cell.x, b.cell.y, 1 if b.complete else 0,
				b.work_done, b.work_required, b.recipe_id, b.idle_reason])
			# Многоcелочность: footprint и список клеток входят в состояние.
			var fp_parts: PackedStringArray = PackedStringArray()
			for fp_cell: Vector2i in BuildingFootprint.building_cells(b):
				fp_parts.append("%d:%d" % [fp_cell.x, fp_cell.y])
			lines.append("b_footprint %d fp=%d cells=%s" % [b.id, b.footprint, ",".join(fp_parts)])
	lines.append("techs " + canonical(_player_techs(player_id)))
	lines.append("research " + canonical(research.get(player_id, {}) as Dictionary))
	lines.append("research_queue " + canonical(research_queue.get(player_id, []) as Array))
	lines.append("production " + canonical(_player_production(player_id)))
	return fnv1a_32("\n".join(lines))


## Полный хеш состояния мира (раздел 2.7): сортированные ключи, float округляются до 1e-4.
## Включает: seed, tick, часы, ресурсы клеток, юнитов (позиция, сытость, навыки,
## экипировка, здоровье), склады/колонии/здания/технологии по player_id, очередь команд.
func state_hash() -> int:
	var lines: Array[String] = []
	lines.append("seed=%d" % (planet.seed_value if planet != null else 0))
	lines.append("tick=%d" % tick)
	lines.append("clock=%s" % canonical({"speed": clock.speed, "paused": clock.paused}))
	if planet != null:
		var sectors: Array[Sector] = planet.sectors.duplicate()
		sectors.sort_custom(func(a: Sector, b: Sector) -> bool: return a.id < b.id)
		for s: Sector in sectors:
			lines.append("sector %d biome=%s threat=%.4f owner=%d" % [s.id, s.biome, s.threat, s.owner])
			for c: SectorCell in s.cells:
				if c.resource == "" and c.dropped_items.is_empty():
					continue
				lines.append("cell %d:%d %s %.4f/%d %s" % [
					c.x, c.y, c.resource, c.amount, c.height, ",".join(c.dropped_items)])
			var dens: Array[Dictionary] = s.dens.duplicate()
			dens.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("id", 0)) < int(b.get("id", 0)))
			for den: Dictionary in dens:
				var dc: Vector2i = den.get("cell", Vector2i(-1, -1)) as Vector2i
				lines.append("den %d sector=%d cell=%d:%d timer=%.4f" % [
					int(den.get("id", 0)), s.id, dc.x, dc.y, float(den.get("spawn_timer", 0.0))])
			var sector_animals: Array[Dictionary] = animals_in_sector(s.id)
			for animal: Dictionary in sector_animals:
				var ac: Vector2i = animal.get("cell", Vector2i(-1, -1)) as Vector2i
				lines.append("animal %d %s sector=%d cell=%d:%d den=%d state=%s hp=%.4f/%.4f timer=%.4f hop=%.4f" % [
					int(animal.get("id", 0)), String(animal.get("species", "")), s.id, ac.x, ac.y,
					int(animal.get("den_id", 0)), String(animal.get("state", "")),
					float(animal.get("hp", 0.0)), float(animal.get("max_hp", 0.0)),
					float(animal.get("timer", 0.0)), float(animal.get("hop_timer", 0.0))])
	var uids: Array = units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = units[key]
		lines.append("unit %d owner=%d sector=%d cell=%d:%d hp=%.4f s=%.4f joy=%.4f type=%s carry=%s:%d hides=%d hunt_cd=%.4f" % [
			u.id, u.owner, u.sector_id, u.cell.x, u.cell.y, u.hp, u.satiety, u.joy, u.type_id,
			u.carry_type, u.carry_amount, u.hunt_hides_pending, u.hunt_cooldown])
		lines.append("unit_extra %d prof=%s|%s|%d sched=%s week=%s prio=%s" % [
			u.id, u.name, u.gender, u.age, canonical(u.schedule), canonical(u.weekly_schedule), canonical(u.priorities)])
		lines.append("unit_origin %d origin=%s traits=%s tp=%d" % [
			u.id, u.origin_id, ",".join(PackedStringArray(u.traits)), u.trait_points])
	for key: Variant in work_tasks.keys():
		var t: WorkTask = world_task(key)
		if t != null:
			lines.append("task %d %s %d %.4f/%.4f" % [t.id, t.kind, t.colony_id, t.work_done, t.work_required])
	# Этап 6: разведка и кулдауны грабежа — состояние симуляции (команды EXPLORE/LOOT_SETTLEMENT).
	var exp_ids: Array = explored.keys()
	exp_ids.sort()
	for key: Variant in exp_ids:
		var secs: Array = (explored[key] as Dictionary).keys()
		secs.sort()
		var parts: PackedStringArray = PackedStringArray()
		for sid: Variant in secs:
			if bool((explored[key] as Dictionary)[sid]):
				parts.append(str(int(sid)))
		lines.append("explored %d %s" % [int(key), ",".join(parts)])
	var cd_ids: Array = loot_cooldowns.keys()
	cd_ids.sort()
	for key: Variant in cd_ids:
		lines.append("loot_cd %d %d" % [int(key), int(loot_cooldowns[key])])
	lines.append("wildlife ready=%d next_animal_id=%d" % [1 if wildlife_initialized else 0, next_animal_id])
	lines.append("next_ids=%d,%d,%d,%d,%d,%d,%d,%d" % [next_unit_id, next_colony_id, next_task_id, next_building_id, next_stockpile_id, command_queue.count, next_command_seq, next_animal_id])
	var pids: Array[int] = player_ids.duplicate()
	pids.sort()
	for pid: int in pids:
		lines.append("player %d part=%d" % [pid, player_state_hash(pid)])
	# Игроки, которых нет в player_ids, но чьи данные есть в состоянии (страховка).
	for key: Variant in techs.keys():
		if not pids.has(int(key)):
			lines.append("extra player %d part=%d" % [int(key), player_state_hash(int(key))])
	for key: Variant in research_queue.keys():
		if not pids.has(int(key)) and not (research_queue[key] as Array).is_empty():
			lines.append("extra queue player %d part=%d" % [int(key), player_state_hash(int(key))])
	for c: Command in command_queue.all_sorted():
		lines.append("cmd " + canonical(c.to_dict()) + " issued=%d exec=%d seq=%d" % [c.issued_tick, c.execute_tick, c.seq])
	return fnv1a_32("\n".join(lines))


## Хелпер для state_hash: задача по ключу словаря work_tasks.
func world_task(key: Variant) -> WorkTask:
	return work_tasks.get(key, null) as WorkTask


## Короткая подпись состояния планеты (для отладки и консольных тестов).
func describe_planet() -> String:
	var lines: PackedStringArray = PackedStringArray()
	if planet == null:
		return "<нет планеты>"
	lines.append("Planet seed=%d grid=%dx%d sector=%dx%d sectors=%d" % [
		planet.seed_value, planet.columns, planet.rows, planet.width, planet.height, planet.sectors.size()])
	for s: Sector in planet.sectors:
		lines.append("  sector %d (%d,%d) biome=%s threat=%.2f passable=%d capital=%s neighbors=%s" % [
			s.id, s.grid_pos.x, s.grid_pos.y, s.biome, s.threat, s.passable_count(),
			str(s.is_capital), str(s.neighbors)])
	return "\n".join(lines)
